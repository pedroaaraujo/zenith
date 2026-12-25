{
    Zenith Framework - HTTP/2 (RFC 9113) e HPACK (RFC 7541)

    A sessão multiplexa a conexão do cliente numa única thread. Cada stream vira
    uma requisição HTTP/1.1 entregue ao servidor por um par de sockets locais, e
    a resposta é convertida de volta em quadros. Rotas, middlewares e SSE rodam
    sem nenhuma alteração.

    Fora do escopo: server push (removido dos navegadores), Upgrade: h2c
    (descontinuado pela RFC 9113) e WebSocket sobre HTTP/2 (RFC 8441); o
    WebSocket continua em HTTP/1.1.
}
unit Zenith.Http2;

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, sockets, ssockets;

const
  HTTP2_PREFACE = 'PRI * HTTP/2.0'#13#10#13#10'SM'#13#10#13#10;
  HTTP2_SUPPORTED = {$IFDEF UNIX}True{$ELSE}False{$ENDIF};

type
  THttp2Header = record
    Name, Value: RawByteString;
  end;
  THttp2Headers = array of THttp2Header;

  { Erro de conexão: encerra a sessão com GOAWAY e o código informado }
  EHttp2 = class(Exception)
  public
    Code: LongWord;
    constructor CreateCode(ACode: LongWord; const AMsg: string);
  end;

  { TZHpackDecoder }

  TZHpackDecoder = class
  private
    FTable: THttp2Headers;   // FTable[0] é a entrada mais recente
    FCount: Integer;
    FSize: Integer;
    FMaxSize: Integer;
    procedure Evict(ALimit: Integer);
    procedure Insert(const AHeader: THttp2Header);
    function Lookup(AIndex: Int64): THttp2Header;
  public
    constructor Create;
    { Decodifica o bloco inteiro, para manter a tabela em dia. Se o total passar
      de AMaxList (0 = sem limite), para de guardar e devolve False. }
    function Decode(const ABlock: RawByteString; AMaxList: Int64; out AHeaders: THttp2Headers): Boolean;
  end;

  { Entrega uma requisição HTTP/1.1 pronta; a resposta sai por ASocket, que passa
    a pertencer a quem recebe quando o resultado é True. }
  TZHttp2Dispatch = function(const ARequest, ARemoteAddress: RawByteString; ASocket: LongInt): Boolean of object;

  { TZHttp2Session }

  TZHttp2Session = class
  private
    type
      TStream = class
        Id: LongWord;
        Request: RawByteString;
        Body: RawByteString;
        Expected: Int64;        // content-length anunciado pelo cliente; -1 = não informado
        IsHead: Boolean;
        Ended: Boolean;         // cliente terminou de enviar
        Sock: LongInt;          // lado da sessão no par local; -1 = fechado
        HeadersSent: Boolean;
        Buffer: RawByteString;  // cabeçalhos da resposta ou corpo aguardando janela
        Remaining: Int64;       // corpo que ainda falta ler; -1 = até fechar
        Window: Int64;
        LastActivity: QWord;
        destructor Destroy; override;
      end;
  private
    FSocket: TSocketStream;
    FDispatch: TZHttp2Dispatch;
    FRemoteAddress: RawByteString;
    FMaxBody, FMaxHeader: Int64;
    FTimeout: QWord;
    FStreams: TFPList;
    FDecoder: TZHpackDecoder;
    FIn: RawByteString;
    FGotSettings: Boolean;
    FClosing: Boolean;
    FLastId: LongWord;
    FWindow, FInitialWindow: Int64;
    FMaxFrame: Integer;
    FBuffered: Int64;
    FResets, FCompleted: Int64;
    FBlock: RawByteString;
    FBlockId: LongWord;
    FBlockEnds: Boolean;
    FLastActivity: QWord;
    FStopped: Boolean;
    procedure SendFrame(AType, AFlags: Byte; AId: LongWord; const APayload: RawByteString);
    procedure SendCode(AType: Byte; AId, AValue: LongWord);
    function Find(AId: LongWord): TStream;
    procedure Drop(AStream: TStream);
    procedure Reset(AStream: TStream; ACode: LongWord);
    procedure Refuse(AStream: TStream; AStatus: Integer);
    procedure ReadClient;
    procedure ParseInput;
    procedure HandleFrame(AType, AFlags: Byte; AId: LongWord; const APayload: RawByteString);
    procedure HandleSettings(AFlags: Byte; AId: LongWord; const P: RawByteString);
    procedure HandleData(AFlags: Byte; AId: LongWord; const P: RawByteString);
    procedure HandleWindow(AId: LongWord; const P: RawByteString);
    procedure FinishBlock;
    function BuildRequest(AStream: TStream; const AHeaders: THttp2Headers): Boolean;
    procedure DispatchStream(AStream: TStream);
    procedure ReadResponse(AStream: TStream);
    function SendResponseHeaders(AStream: TStream): Boolean;
    procedure Flush(AStream: TStream);
    procedure CheckTimeouts;
  public
    constructor Create(ASocket: TSocketStream; const AInitial, ARemoteAddress: RawByteString;
      ADispatch: TZHttp2Dispatch; AMaxBody, AMaxHeader: Int64; ATimeoutMs: Integer);
    destructor Destroy; override;
    { Roda até o cliente sair, dar erro, ficar ocioso ou Stop ser chamado }
    procedure Run;
    procedure Stop;
    { Abandona as requisições em andamento }
    procedure DropAll;
  end;

{ Valor literal, sem Huffman nem tabela dinâmica: o codificador não guarda estado }
function HpackEncode(const AName, AValue: RawByteString): RawByteString;
function HpackHuffmanDecode(const S: RawByteString): RawByteString;

var
  { Ligado pelo servidor quando HTTP/2 está ativo; lido pela negociação TLS (ALPN) }
  ZenithHttp2Enabled: Boolean = False;

implementation

{$I Zenith.Http2.Tables.inc}

const
  FT_DATA = 0; FT_HEADERS = 1; FT_PRIORITY = 2; FT_RST = 3; FT_SETTINGS = 4;
  FT_PUSH = 5; FT_PING = 6; FT_GOAWAY = 7; FT_WINDOW = 8; FT_CONTINUATION = 9;

  FL_END_STREAM = 1; FL_ACK = 1; FL_END_HEADERS = 4; FL_PADDED = 8; FL_PRIORITY = $20;

  E_NO_ERROR = 0; E_PROTOCOL = 1; E_INTERNAL = 2; E_FLOW = 3; E_STREAM_CLOSED = 5;
  E_FRAME_SIZE = 6; E_REFUSED = 7; E_CANCEL = 8; E_COMPRESSION = 9; E_CALM = 11;

  MAX_STREAMS = 100;
  LOCAL_WINDOW = 1024 * 1024;
  LOCAL_FRAME = 16384;
  DEFAULT_WINDOW = 65535;
  MAX_WINDOW = $7FFFFFFF;
  TABLE_LIMIT = 4096;
  IDLE_TIMEOUT_MS = 60000;
  POLL_MS = 250;

type
  THuffmanNode = record
    Next: array[0..1] of SmallInt;
    Symbol: SmallInt;
  end;

var
  Huffman: array of THuffmanNode;

procedure BuildHuffman;
var
  I, B, Node, Bit, Count: Integer;

  function NewNode: Integer;
  begin
    if Count = Length(Huffman) then
      SetLength(Huffman, Count + 128);
    Huffman[Count].Next[0] := -1;
    Huffman[Count].Next[1] := -1;
    Huffman[Count].Symbol := -1;
    Result := Count;
    Inc(Count);
  end;

begin
  Count := 0;
  NewNode;
  for I := 0 to 256 do
  begin
    Node := 0;
    for B := HPACK_HUFFMAN[I, 1] - 1 downto 0 do
    begin
      Bit := (HPACK_HUFFMAN[I, 0] shr B) and 1;
      if Huffman[Node].Next[Bit] < 0 then
        Huffman[Node].Next[Bit] := NewNode;
      Node := Huffman[Node].Next[Bit];
    end;
    Huffman[Node].Symbol := I;
  end;
end;

function HpackHuffmanDecode(const S: RawByteString): RawByteString;
var
  I, B, Bit, Node, Depth, Len: Integer;
  Ones: Boolean;
begin
  SetLength(Result, Length(S) * 8 div 5 + 1);
  Len := 0;
  Node := 0;
  Depth := 0;
  Ones := True;
  for I := 1 to Length(S) do
    for B := 7 downto 0 do
    begin
      Bit := (Ord(S[I]) shr B) and 1;
      Node := Huffman[Node].Next[Bit];
      Inc(Depth);
      Ones := Ones and (Bit = 1);
      if Huffman[Node].Symbol >= 0 then
      begin
        if Huffman[Node].Symbol = 256 then
          raise EHttp2.CreateCode(E_COMPRESSION, 'EOS no texto Huffman');
        Inc(Len);
        Result[Len] := Chr(Huffman[Node].Symbol);
        Node := 0;
        Depth := 0;
        Ones := True;
      end;
    end;
  { O preenchimento final tem menos de 8 bits, todos 1 }
  if (Depth > 7) or not Ones then
    raise EHttp2.CreateCode(E_COMPRESSION, 'Preenchimento Huffman inválido');
  SetLength(Result, Len);
end;

function EncodeInt(AValue: LongWord; APrefix: Integer; AFirst: Byte): RawByteString;
var
  Max: LongWord;
begin
  Max := (1 shl APrefix) - 1;
  if AValue < Max then
    Exit(Chr(AFirst or AValue));
  Result := Chr(AFirst or Max);
  Dec(AValue, Max);
  while AValue >= 128 do
  begin
    Result := Result + Chr((AValue and 127) or 128);
    AValue := AValue shr 7;
  end;
  Result := Result + Chr(AValue);
end;

function HpackEncode(const AName, AValue: RawByteString): RawByteString;
begin
  Result := #0 + EncodeInt(Length(AName), 7, 0) + AName + EncodeInt(Length(AValue), 7, 0) + AValue;
end;

function BE32(const S: RawByteString; APos: Integer): LongWord;
begin
  Result := (LongWord(Ord(S[APos])) shl 24) or (LongWord(Ord(S[APos + 1])) shl 16) or
            (LongWord(Ord(S[APos + 2])) shl 8) or Ord(S[APos + 3]);
end;

function ToBE32(AValue: LongWord): RawByteString;
begin
  Result := Chr(AValue shr 24) + Chr((AValue shr 16) and 255) + Chr((AValue shr 8) and 255) + Chr(AValue and 255);
end;

function IsToken(const S: RawByteString): Boolean;
var
  I: Integer;
begin
  Result := S <> '';
  for I := 1 to Length(S) do
    if not (S[I] in ['!', '#'..'''', '*', '+', '-', '.', '0'..'9', 'A'..'Z', '^'..'z', '|', '~']) then
      Exit(False);
end;

{ EHttp2 }

constructor EHttp2.CreateCode(ACode: LongWord; const AMsg: string);
begin
  inherited Create('HTTP/2: ' + AMsg);
  Code := ACode;
end;

{ TZHpackDecoder }

constructor TZHpackDecoder.Create;
begin
  FMaxSize := TABLE_LIMIT;
  SetLength(FTable, TABLE_LIMIT div 32 + 1);
end;

procedure TZHpackDecoder.Evict(ALimit: Integer);
begin
  while (FCount > 0) and (FSize > ALimit) do
  begin
    Dec(FCount);
    Dec(FSize, Length(FTable[FCount].Name) + Length(FTable[FCount].Value) + 32);
    FTable[FCount] := Default(THttp2Header);
  end;
end;

procedure TZHpackDecoder.Insert(const AHeader: THttp2Header);
var
  Size, I: Integer;
begin
  Size := Length(AHeader.Name) + Length(AHeader.Value) + 32;
  Evict(FMaxSize - Size);
  if Size > FMaxSize then
    Exit;
  for I := FCount downto 1 do
    FTable[I] := FTable[I - 1];
  FTable[0] := AHeader;
  Inc(FCount);
  Inc(FSize, Size);
end;

function TZHpackDecoder.Lookup(AIndex: Int64): THttp2Header;
begin
  if (AIndex >= 1) and (AIndex <= HPACK_STATIC_COUNT) then
  begin
    Result.Name := HPACK_STATIC[AIndex, 0];
    Result.Value := HPACK_STATIC[AIndex, 1];
  end
  else if (AIndex > HPACK_STATIC_COUNT) and (AIndex - HPACK_STATIC_COUNT <= FCount) then
    Result := FTable[AIndex - HPACK_STATIC_COUNT - 1]
  else
    raise EHttp2.CreateCode(E_COMPRESSION, 'Índice HPACK inválido');
end;

function TZHpackDecoder.Decode(const ABlock: RawByteString; AMaxList: Int64; out AHeaders: THttp2Headers): Boolean;
var
  P, Count: Integer;
  Total: Int64;

  function ReadByte: Byte;
  begin
    if P > Length(ABlock) then
      raise EHttp2.CreateCode(E_COMPRESSION, 'Bloco HPACK truncado');
    Result := Ord(ABlock[P]);
    Inc(P);
  end;

  function ReadInt(APrefix: Integer): Int64;
  var
    B: Byte;
    Shift: Integer;
  begin
    Result := ReadByte and ((1 shl APrefix) - 1);
    if Result < (1 shl APrefix) - 1 then
      Exit;
    Shift := 0;
    repeat
      B := ReadByte;
      if Shift > 28 then
        raise EHttp2.CreateCode(E_COMPRESSION, 'Inteiro HPACK grande demais');
      Inc(Result, Int64(B and 127) shl Shift);
      Inc(Shift, 7);
    until B < 128;
  end;

  function ReadText: RawByteString;
  var
    Coded: Boolean;
    L: Int64;
  begin
    if P > Length(ABlock) then
      raise EHttp2.CreateCode(E_COMPRESSION, 'Bloco HPACK truncado');
    Coded := Ord(ABlock[P]) >= 128;
    L := ReadInt(7);
    if L > Length(ABlock) - P + 1 then
      raise EHttp2.CreateCode(E_COMPRESSION, 'Texto HPACK truncado');
    Result := Copy(ABlock, P, L);
    Inc(P, L);
    if Coded then
      Result := HpackHuffmanDecode(Result);
  end;

  procedure Add(const AHeader: THttp2Header);
  begin
    Inc(Total, Length(AHeader.Name) + Length(AHeader.Value) + 32);
    if (AMaxList > 0) and (Total > AMaxList) then
      Exit;
    if Count = Length(AHeaders) then
      SetLength(AHeaders, Count * 2 + 16);
    AHeaders[Count] := AHeader;
    Inc(Count);
  end;

var
  B: Byte;
  H: THttp2Header;
  Index: Int64;
begin
  AHeaders := nil;
  P := 1;
  Count := 0;
  Total := 0;
  while P <= Length(ABlock) do
  begin
    B := Ord(ABlock[P]);
    if B >= 128 then
      Add(Lookup(ReadInt(7)))
    else if (B and $E0) = $20 then
    begin
      if Total > 0 then
        raise EHttp2.CreateCode(E_COMPRESSION, 'Tamanho da tabela fora do início do bloco');
      Index := ReadInt(5);
      if Index > TABLE_LIMIT then
        raise EHttp2.CreateCode(E_COMPRESSION, 'Tabela HPACK acima do limite');
      FMaxSize := Index;
      Evict(FMaxSize);
    end
    else
    begin
      if B >= 64 then
        Index := ReadInt(6)
      else
        Index := ReadInt(4);
      if Index > 0 then
        H.Name := Lookup(Index).Name
      else
        H.Name := ReadText;
      H.Value := ReadText;
      if B >= 64 then
        Insert(H);
      Add(H);
    end;
  end;
  SetLength(AHeaders, Count);
  Result := (AMaxList <= 0) or (Total <= AMaxList);
end;

{ TZHttp2Session.TStream }

destructor TZHttp2Session.TStream.Destroy;
begin
  { Fechar o par avisa quem ainda escreve a resposta, como um cliente que saiu }
  if Sock >= 0 then
    CloseSocket(Sock);
  inherited Destroy;
end;

{ TZHttp2Session }

constructor TZHttp2Session.Create(ASocket: TSocketStream; const AInitial, ARemoteAddress: RawByteString;
  ADispatch: TZHttp2Dispatch; AMaxBody, AMaxHeader: Int64; ATimeoutMs: Integer);
begin
  FSocket := ASocket;
  FIn := AInitial;
  FRemoteAddress := ARemoteAddress;
  FDispatch := ADispatch;
  FMaxBody := AMaxBody;
  FMaxHeader := AMaxHeader;
  FTimeout := ATimeoutMs;
  FStreams := TFPList.Create;
  FDecoder := TZHpackDecoder.Create;
  FWindow := DEFAULT_WINDOW;
  FInitialWindow := DEFAULT_WINDOW;
  FMaxFrame := LOCAL_FRAME;
end;

procedure TZHttp2Session.DropAll;
begin
  while FStreams.Count > 0 do
    Drop(TStream(FStreams[0]));
end;

destructor TZHttp2Session.Destroy;
begin
  DropAll;
  FreeAndNil(FStreams);
  FreeAndNil(FDecoder);
  inherited Destroy;
end;

{ Chamada de outra thread; a sessão percebe em até POLL_MS }
procedure TZHttp2Session.Stop;
begin
  FStopped := True;
end;

procedure TZHttp2Session.SendFrame(AType, AFlags: Byte; AId: LongWord; const APayload: RawByteString);
var
  Frame: RawByteString;
  L: Integer;
begin
  L := Length(APayload);
  Frame := Chr(L shr 16) + Chr((L shr 8) and 255) + Chr(L and 255) + Chr(AType) + Chr(AFlags) + ToBE32(AId) + APayload;
  FSocket.WriteBuffer(Frame[1], Length(Frame));
end;

procedure TZHttp2Session.SendCode(AType: Byte; AId, AValue: LongWord);
begin
  SendFrame(AType, 0, AId, ToBE32(AValue));
end;

function TZHttp2Session.Find(AId: LongWord): TStream;
var
  I: Integer;
begin
  for I := 0 to FStreams.Count - 1 do
    if TStream(FStreams[I]).Id = AId then
      Exit(TStream(FStreams[I]));
  Result := nil;
end;

procedure TZHttp2Session.Drop(AStream: TStream);
begin
  Dec(FBuffered, Length(AStream.Body));
  FStreams.Remove(AStream);
  AStream.Free;
end;

procedure TZHttp2Session.Reset(AStream: TStream; ACode: LongWord);
begin
  SendCode(FT_RST, AStream.Id, ACode);
  Drop(AStream);
end;

{ Recusa a requisição sem passá-la ao servidor }
procedure TZHttp2Session.Refuse(AStream: TStream; AStatus: Integer);
begin
  SendFrame(FT_HEADERS, FL_END_HEADERS or FL_END_STREAM, AStream.Id,
    HpackEncode(':status', IntToStr(AStatus)) + HpackEncode('content-length', '0'));
  if AStream.Ended then
    Drop(AStream)
  else
    Reset(AStream, E_NO_ERROR);
end;

procedure TZHttp2Session.ReadClient;
var
  Buf: array[0..LOCAL_FRAME - 1] of Byte;
  N, L: Integer;
begin
  { O buffer comporta um registro TLS inteiro (16 KB): nada decifrado fica
    retido no OpenSSL, onde o poll não enxergaria }
  N := FSocket.Read(Buf, SizeOf(Buf));
  if N <= 0 then
  begin
    FStopped := True;
    Exit;
  end;
  L := Length(FIn);
  SetLength(FIn, L + N);
  Move(Buf, FIn[L + 1], N);
end;

procedure TZHttp2Session.ParseInput;
var
  P, L: Integer;
begin
  P := 1;
  while Length(FIn) - P + 1 >= 9 do
  begin
    L := (Ord(FIn[P]) shl 16) or (Ord(FIn[P + 1]) shl 8) or Ord(FIn[P + 2]);
    if L > LOCAL_FRAME then
      raise EHttp2.CreateCode(E_FRAME_SIZE, 'Quadro maior que o permitido');
    if Length(FIn) - P + 1 < 9 + L then
      Break;
    HandleFrame(Ord(FIn[P + 3]), Ord(FIn[P + 4]), BE32(FIn, P + 5) and MAX_WINDOW, Copy(FIn, P + 9, L));
    Inc(P, 9 + L);
  end;
  Delete(FIn, 1, P - 1);
end;

procedure TZHttp2Session.HandleFrame(AType, AFlags: Byte; AId: LongWord; const APayload: RawByteString);
var
  P: RawByteString;
  S: TStream;

  procedure Need(AOk: Boolean; ACode: LongWord; const AMsg: string);
  begin
    if not AOk then
      raise EHttp2.CreateCode(ACode, AMsg);
  end;

  procedure Unpad;
  var
    Pad: Integer;
  begin
    P := APayload;
    if (AFlags and FL_PADDED) = 0 then
      Exit;
    Need(P <> '', E_FRAME_SIZE, 'Quadro sem tamanho do preenchimento');
    Pad := Ord(P[1]);
    Need(Pad < Length(P), E_PROTOCOL, 'Preenchimento maior que o quadro');
    P := Copy(P, 2, Length(P) - 1 - Pad);
  end;

begin
  Need(FGotSettings or (AType = FT_SETTINGS), E_PROTOCOL, 'O primeiro quadro deve ser SETTINGS');
  Need((FBlockId = 0) or ((AType = FT_CONTINUATION) and (AId = FBlockId)), E_PROTOCOL, 'Cabeçalhos interrompidos');
  if AType in [FT_DATA, FT_HEADERS, FT_PRIORITY, FT_RST, FT_CONTINUATION] then
    Need(AId <> 0, E_PROTOCOL, 'Quadro exige stream');
  if AType in [FT_DATA, FT_RST] then
    Need(AId <= FLastId, E_PROTOCOL, 'Stream ainda não aberto');
  case AType of
    FT_DATA:
      begin
        Unpad;
        { Devolve a janela na hora: o limite real é o do corpo, em HandleData }
        if APayload <> '' then
          SendCode(FT_WINDOW, 0, Length(APayload));
        S := Find(AId);
        if (S <> nil) and not S.Ended and (APayload <> '') and ((AFlags and FL_END_STREAM) = 0) then
          SendCode(FT_WINDOW, AId, Length(APayload));
        HandleData(AFlags, AId, P);
      end;
    FT_HEADERS:
      begin
        Unpad;
        if (AFlags and FL_PRIORITY) <> 0 then
        begin
          Need(Length(P) >= 5, E_FRAME_SIZE, 'Prioridade truncada');
          Delete(P, 1, 5);
        end;
        FBlock := P;
        FBlockId := AId;
        FBlockEnds := (AFlags and FL_END_STREAM) <> 0;
        if (AFlags and FL_END_HEADERS) <> 0 then
          FinishBlock;
      end;
    FT_CONTINUATION:
      begin
        Need(FBlockId <> 0, E_PROTOCOL, 'CONTINUATION sem HEADERS');
        Need((APayload <> '') or ((AFlags and FL_END_HEADERS) <> 0), E_CALM, 'CONTINUATION vazio');
        FBlock := FBlock + APayload;
        Need((FMaxHeader <= 0) or (Length(FBlock) <= FMaxHeader * 2), E_CALM, 'Cabeçalhos grandes demais');
        if (AFlags and FL_END_HEADERS) <> 0 then
          FinishBlock;
      end;
    FT_PRIORITY:
      Need(Length(APayload) = 5, E_FRAME_SIZE, 'PRIORITY inválido');
    FT_RST:
      begin
        Need(Length(APayload) = 4, E_FRAME_SIZE, 'RST_STREAM inválido');
        S := Find(AId);
        if S <> nil then
        begin
          Drop(S);
          { Abrir e cancelar em massa ocupa o servidor sem custo para o cliente }
          Inc(FResets);
          Need(FResets <= MAX_STREAMS + 2 * FCompleted, E_CALM, 'Cancelamentos em excesso');
        end;
      end;
    FT_SETTINGS:
      HandleSettings(AFlags, AId, APayload);
    FT_PUSH:
      Need(False, E_PROTOCOL, 'Cliente não pode enviar PUSH_PROMISE');
    FT_PING:
      begin
        Need(AId = 0, E_PROTOCOL, 'PING em stream');
        Need(Length(APayload) = 8, E_FRAME_SIZE, 'PING inválido');
        if (AFlags and FL_ACK) = 0 then
          SendFrame(FT_PING, FL_ACK, 0, APayload);
      end;
    FT_GOAWAY:
      begin
        Need(AId = 0, E_PROTOCOL, 'GOAWAY em stream');
        FClosing := True;
      end;
    FT_WINDOW:
      HandleWindow(AId, APayload);
  end;
end;

procedure TZHttp2Session.HandleSettings(AFlags: Byte; AId: LongWord; const P: RawByteString);
var
  I, J, Key: Integer;
  Value: LongWord;
  Delta: Int64;
begin
  if AId <> 0 then
    raise EHttp2.CreateCode(E_PROTOCOL, 'SETTINGS em stream');
  if (AFlags and FL_ACK) <> 0 then
  begin
    if P <> '' then
      raise EHttp2.CreateCode(E_FRAME_SIZE, 'Confirmação de SETTINGS com conteúdo');
    if not FGotSettings then
      raise EHttp2.CreateCode(E_PROTOCOL, 'O primeiro quadro deve ser SETTINGS');
    Exit;
  end;
  if Length(P) mod 6 <> 0 then
    raise EHttp2.CreateCode(E_FRAME_SIZE, 'SETTINGS inválido');
  FGotSettings := True;
  for I := 0 to Length(P) div 6 - 1 do
  begin
    Key := (Ord(P[I * 6 + 1]) shl 8) or Ord(P[I * 6 + 2]);
    Value := BE32(P, I * 6 + 3);
    case Key of
      2: if Value > 1 then
           raise EHttp2.CreateCode(E_PROTOCOL, 'ENABLE_PUSH inválido');
      4:
        begin
          if Value > MAX_WINDOW then
            raise EHttp2.CreateCode(E_FLOW, 'Janela inicial inválida');
          Delta := Int64(Value) - FInitialWindow;
          FInitialWindow := Value;
          for J := 0 to FStreams.Count - 1 do
          begin
            Inc(TStream(FStreams[J]).Window, Delta);
            if TStream(FStreams[J]).Window > MAX_WINDOW then
              raise EHttp2.CreateCode(E_FLOW, 'Janela acima do limite');
          end;
        end;
      5:
        begin
          if (Value < LOCAL_FRAME) or (Value > $FFFFFF) then
            raise EHttp2.CreateCode(E_PROTOCOL, 'Tamanho de quadro inválido');
          FMaxFrame := Value;
        end;
    end;
  end;
  SendFrame(FT_SETTINGS, FL_ACK, 0, '');
end;

procedure TZHttp2Session.HandleWindow(AId: LongWord; const P: RawByteString);
var
  Inc_: LongWord;
  S: TStream;
begin
  if Length(P) <> 4 then
    raise EHttp2.CreateCode(E_FRAME_SIZE, 'WINDOW_UPDATE inválido');
  if AId > FLastId then
    raise EHttp2.CreateCode(E_PROTOCOL, 'Stream ainda não aberto');
  Inc_ := BE32(P, 1) and MAX_WINDOW;
  if AId = 0 then
  begin
    if Inc_ = 0 then
      raise EHttp2.CreateCode(E_PROTOCOL, 'Incremento de janela zero');
    Inc(FWindow, Inc_);
    if FWindow > MAX_WINDOW then
      raise EHttp2.CreateCode(E_FLOW, 'Janela acima do limite');
    Exit;
  end;
  S := Find(AId);
  if S = nil then
    Exit;
  Inc(S.Window, Inc_);
  if Inc_ = 0 then
    Reset(S, E_PROTOCOL)
  else if S.Window > MAX_WINDOW then
    Reset(S, E_FLOW);
end;

procedure TZHttp2Session.HandleData(AFlags: Byte; AId: LongWord; const P: RawByteString);
var
  S: TStream;
begin
  S := Find(AId);
  if S = nil then
    Exit; // stream já encerrado; os quadros ainda estavam a caminho
  if S.Ended then
  begin
    Reset(S, E_STREAM_CLOSED);
    Exit;
  end;
  S.LastActivity := GetTickCount64;
  S.Body := S.Body + P;
  Inc(FBuffered, Length(P));
  S.Ended := (AFlags and FL_END_STREAM) <> 0;
  if (FMaxBody > 0) and (Length(S.Body) > FMaxBody) then
    Refuse(S, 413)
  else if (FMaxBody > 0) and (FBuffered > FMaxBody * 4) then
    Reset(S, E_CALM)
  else if S.Ended then
    DispatchStream(S);
end;

procedure TZHttp2Session.FinishBlock;
var
  Headers: THttp2Headers;
  S: TStream;
  Fits: Boolean;
  Id: LongWord;
begin
  Id := FBlockId;
  FBlockId := 0;
  Fits := FDecoder.Decode(FBlock, FMaxHeader, Headers);
  FBlock := '';
  S := Find(Id);
  if S <> nil then
  begin
    { Trailers: encerram o corpo; o conteúdo não é usado pelas rotas }
    if S.Ended then
      Reset(S, E_STREAM_CLOSED)
    else if not FBlockEnds then
      Reset(S, E_PROTOCOL)
    else
    begin
      S.Ended := True;
      DispatchStream(S);
    end;
    Exit;
  end;
  if (Id and 1) = 0 then
    raise EHttp2.CreateCode(E_PROTOCOL, 'Stream de cliente deve ser ímpar');
  if Id <= FLastId then
    Exit; // trailers de stream já encerrado
  FLastId := Id;
  if FClosing or (FStreams.Count >= MAX_STREAMS) then
  begin
    SendCode(FT_RST, Id, E_REFUSED);
    Exit;
  end;
  S := TStream.Create;
  S.Id := Id;
  S.Sock := -1;
  S.Expected := -1;
  S.Remaining := -1;
  S.Window := FInitialWindow;
  S.Ended := FBlockEnds;
  S.LastActivity := GetTickCount64;
  FStreams.Add(S);
  if not Fits then
    Refuse(S, 431)
  else if not BuildRequest(S, Headers) then
    Reset(S, E_PROTOCOL)
  else if (FMaxBody > 0) and (S.Expected > FMaxBody) then
    Refuse(S, 413)
  else if S.Ended then
    DispatchStream(S);
end;

{ Monta linha inicial e cabeçalhos HTTP/1.1. Tudo que permitiria forjar outra
  requisição (quebra de linha, espaço, cabeçalho de conexão) é recusado. }
function TZHttp2Session.BuildRequest(AStream: TStream; const AHeaders: THttp2Headers): Boolean;
var
  Method, Path, Scheme, Authority, Cookie, Lines, V: RawByteString;
  I, J: Integer;
  Regular, HasHost: Boolean;

  function SetPseudo(var ATarget: RawByteString): Boolean;
  begin
    Result := (ATarget = '') and (V <> '') and not Regular;
    ATarget := V;
  end;

begin
  Result := False;
  Method := ''; Path := ''; Scheme := ''; Authority := ''; Cookie := ''; Lines := '';
  Regular := False;
  HasHost := False;
  for I := 0 to High(AHeaders) do
  begin
    V := AHeaders[I].Value;
    for J := 1 to Length(V) do
      if V[J] in [#0, #10, #13] then
        Exit;
    V := Trim(V);
    if (AHeaders[I].Name <> '') and (AHeaders[I].Name[1] = ':') then
    begin
      case AHeaders[I].Name of
        ':method': if not SetPseudo(Method) then Exit;
        ':path': if not SetPseudo(Path) then Exit;
        ':scheme': if not SetPseudo(Scheme) then Exit;
        ':authority': if not SetPseudo(Authority) then Exit;
      else
        Exit;
      end;
      Continue;
    end;
    Regular := True;
    if not IsToken(AHeaders[I].Name) or (LowerCase(AHeaders[I].Name) <> AHeaders[I].Name) then
      Exit;
    case AHeaders[I].Name of
      'connection', 'keep-alive', 'proxy-connection', 'transfer-encoding', 'upgrade':
        Exit;
      'te':
        if V <> 'trailers' then
          Exit;
      'content-length':
        begin
          if (AStream.Expected >= 0) or not TryStrToInt64(V, AStream.Expected) or (AStream.Expected < 0) then
            Exit;
        end;
      'cookie':
        begin
          if Cookie <> '' then
            Cookie := Cookie + '; ';
          Cookie := Cookie + V;
        end;
      'host':
        begin
          if HasHost then
            Exit;
          HasHost := True;
          if Authority = '' then
            Lines := Lines + 'host: ' + V + #13#10;
        end;
    else
      Lines := Lines + AHeaders[I].Name + ': ' + V + #13#10;
    end;
  end;
  if not IsToken(Method) or (Method = 'CONNECT') or (Scheme = '') or (Path = '') or
     not ((Path[1] = '/') or ((Path = '*') and (Method = 'OPTIONS'))) then
    Exit;
  for I := 1 to Length(Path) do
    if Path[I] in [#0..' ', #127] then
      Exit;
  if Authority <> '' then
    Lines := 'host: ' + Authority + #13#10 + Lines;
  if Cookie <> '' then
    Lines := Lines + 'cookie: ' + Cookie + #13#10;
  AStream.IsHead := Method = 'HEAD';
  AStream.Request := Method + ' ' + Path + ' HTTP/1.1'#13#10 + Lines;
  Result := True;
end;

procedure TZHttp2Session.DispatchStream(AStream: TStream);
{$IFDEF UNIX}
var
  Pair: array[0..1] of cint;
  Request: RawByteString;
{$ENDIF}
begin
  if (AStream.Expected >= 0) and (AStream.Expected <> Length(AStream.Body)) then
  begin
    Reset(AStream, E_PROTOCOL);
    Exit;
  end;
  {$IFDEF UNIX}
  if fpSocketPair(AF_UNIX, SOCK_STREAM, 0, @Pair) <> 0 then
  begin
    Refuse(AStream, 503);
    Exit;
  end;
  FpFcntl(Pair[0], F_SETFD, 1 {FD_CLOEXEC});
  FpFcntl(Pair[1], F_SETFD, 1 {FD_CLOEXEC});
  AStream.Sock := Pair[0];
  Request := AStream.Request;
  if AStream.Body <> '' then
    Request := Request + 'content-length: ' + IntToStr(Length(AStream.Body)) + #13#10;
  Request := Request + #13#10 + AStream.Body;
  Dec(FBuffered, Length(AStream.Body));
  AStream.Body := '';
  AStream.Request := '';
  if not FDispatch(Request, FRemoteAddress, Pair[1]) then
  begin
    CloseSocket(Pair[1]);
    Refuse(AStream, 503);
  end;
  {$ENDIF}
end;

procedure TZHttp2Session.ReadResponse(AStream: TStream);
var
  Buf: array[0..LOCAL_FRAME - 1] of Byte;
  N, L: Integer;
begin
  N := fpRecv(AStream.Sock, @Buf, SizeOf(Buf), 0);
  if N > 0 then
  begin
    L := Length(AStream.Buffer);
    SetLength(AStream.Buffer, L + N);
    Move(Buf, AStream.Buffer[L + 1], N);
    if not AStream.HeadersSent and not SendResponseHeaders(AStream) then
      Exit;
    if (AStream.Remaining >= 0) and (Length(AStream.Buffer) > AStream.Remaining) then
      SetLength(AStream.Buffer, AStream.Remaining);
  end
  else
  begin
    CloseSocket(AStream.Sock);
    AStream.Sock := -1;
    { Fechou antes de completar a resposta: o cliente precisa saber que falhou }
    if not AStream.HeadersSent or (AStream.Remaining > 0) then
    begin
      Reset(AStream, E_INTERNAL);
      Exit;
    end;
    AStream.Remaining := 0;
  end;
  Flush(AStream);
end;

{ Devolve False enquanto os cabeçalhos não chegaram inteiros ou se a resposta já terminou }
function TZHttp2Session.SendResponseHeaders(AStream: TStream): Boolean;
var
  Head, Line, Name, Value, Block, Part: RawByteString;
  P, Status: Integer;
  Flags: Byte;
begin
  Result := False;
  P := Pos(#13#10#13#10, AStream.Buffer);
  if P = 0 then
    Exit;
  Head := Copy(AStream.Buffer, 1, P + 1);
  Delete(AStream.Buffer, 1, P + 3);
  Status := StrToIntDef(Copy(Head, 10, 3), 0);
  if (Status < 200) or (Status > 599) then
  begin
    Reset(AStream, E_INTERNAL);
    Exit;
  end;
  Block := HpackEncode(':status', IntToStr(Status));
  Delete(Head, 1, Pos(#13#10, Head) + 1);
  while Head <> '' do
  begin
    P := Pos(#13#10, Head);
    Line := Copy(Head, 1, P - 1);
    Delete(Head, 1, P + 1);
    P := Pos(':', Line);
    if P <= 1 then
      Continue;
    Name := LowerCase(Trim(Copy(Line, 1, P - 1)));
    Value := Trim(Copy(Line, P + 1, MaxInt));
    case Name of
      'connection', 'keep-alive', 'proxy-connection', 'transfer-encoding', 'upgrade':
        Continue;
      'content-length':
        AStream.Remaining := StrToInt64Def(Value, -1);
    end;
    Block := Block + HpackEncode(Name, Value);
  end;
  if AStream.IsHead or (Status = 204) or (Status = 304) then
  begin
    AStream.Remaining := 0;
    AStream.Buffer := '';
  end;
  AStream.HeadersSent := True;
  Flags := 0;
  if AStream.Remaining = 0 then
    Flags := FL_END_STREAM;
  Part := Copy(Block, 1, FMaxFrame);
  Delete(Block, 1, FMaxFrame);
  if Block = '' then
    Flags := Flags or FL_END_HEADERS;
  SendFrame(FT_HEADERS, Flags, AStream.Id, Part);
  while Block <> '' do
  begin
    Part := Copy(Block, 1, FMaxFrame);
    Delete(Block, 1, FMaxFrame);
    SendFrame(FT_CONTINUATION, Ord(Block = '') * FL_END_HEADERS, AStream.Id, Part);
  end;
  if AStream.Remaining = 0 then
  begin
    Inc(FCompleted);
    Drop(AStream);
    Exit;
  end;
  Result := True;
end;

{ Envia o que a janela do cliente permite. O que sobra fica retido e a leitura da
  resposta para, então quem escreve espera, como num cliente HTTP/1.1 lento. }
procedure TZHttp2Session.Flush(AStream: TStream);
var
  N: Int64;
  Part: RawByteString;
begin
  while AStream.Buffer <> '' do
  begin
    N := Length(AStream.Buffer);
    if N > FMaxFrame then N := FMaxFrame;
    if N > FWindow then N := FWindow;
    if N > AStream.Window then N := AStream.Window;
    if N <= 0 then
      Exit;
    Part := Copy(AStream.Buffer, 1, N);
    Delete(AStream.Buffer, 1, N);
    Dec(FWindow, N);
    Dec(AStream.Window, N);
    if AStream.Remaining > 0 then
      Dec(AStream.Remaining, N);
    SendFrame(FT_DATA, Ord((AStream.Remaining = 0) and (AStream.Buffer = '')) * FL_END_STREAM, AStream.Id, Part);
    if (AStream.Remaining = 0) and (AStream.Buffer = '') then
    begin
      Inc(FCompleted);
      Drop(AStream);
      Exit;
    end;
  end;
  if AStream.Remaining = 0 then
  begin
    SendFrame(FT_DATA, FL_END_STREAM, AStream.Id, '');
    Inc(FCompleted);
    Drop(AStream);
  end;
end;

procedure TZHttp2Session.CheckTimeouts;
var
  I: Integer;
  Idle: QWord;
  S: TStream;
begin
  for I := FStreams.Count - 1 downto 0 do
  begin
    S := TStream(FStreams[I]);
    if (FTimeout > 0) and not S.Ended and (GetTickCount64 - S.LastActivity > FTimeout) then
      Refuse(S, 408);
  end;
  Idle := IDLE_TIMEOUT_MS;
  if (FTimeout > 0) and (FTimeout < Idle) then
    Idle := FTimeout;
  if (FStreams.Count = 0) and (FClosing or (GetTickCount64 - FLastActivity > Idle)) then
    FStopped := True;
end;

procedure TZHttp2Session.Run;
{$IFDEF UNIX}
var
  Fds: array[0..MAX_STREAMS] of TPollFd;
  Waiting: array[0..MAX_STREAMS] of TStream;
  I, Count: Integer;

  function MaxHeaderSetting: RawByteString;
  begin
    Result := '';
    if FMaxHeader > 0 then
      Result := #0#6 + ToBE32(FMaxHeader);
  end;

  procedure GoAway(ACode: LongWord);
  begin
    SendFrame(FT_GOAWAY, 0, 0, ToBE32(FLastId) + ToBE32(ACode));
    { Sem dados a enviar depois disto; o cliente ainda recebe o GOAWAY }
    fpShutdown(FSocket.Handle, SHUT_WR);
  end;

begin
  try
    FLastActivity := GetTickCount64;
    FSocket.IOTimeout := FTimeout;
    SendFrame(FT_SETTINGS, 0, 0,
      #0#3 + ToBE32(MAX_STREAMS) + #0#4 + ToBE32(LOCAL_WINDOW) + MaxHeaderSetting);
    SendCode(FT_WINDOW, 0, LOCAL_WINDOW - DEFAULT_WINDOW);
    ParseInput;
    while not FStopped do
    begin
      Fds[0].fd := FSocket.Handle;
      Fds[0].events := POLLIN;
      Fds[0].revents := 0;
      Count := 0;
      for I := 0 to FStreams.Count - 1 do
        if (TStream(FStreams[I]).Sock >= 0) and
           (not TStream(FStreams[I]).HeadersSent or (TStream(FStreams[I]).Buffer = '')) then
        begin
          Inc(Count);
          Waiting[Count] := TStream(FStreams[I]);
          Fds[Count].fd := Waiting[Count].Sock;
          Fds[Count].events := POLLIN;
          Fds[Count].revents := 0;
        end;
      if (FpPoll(@Fds, Count + 1, POLL_MS) < 0) and (fpgeterrno <> ESysEINTR) then
        raise EHttp2.CreateCode(E_INTERNAL, 'Falha ao aguardar dados');
      { Respostas primeiro: a leitura do cliente pode descartar streams da lista }
      for I := 1 to Count do
        if Fds[I].revents <> 0 then
        begin
          FLastActivity := GetTickCount64;
          ReadResponse(Waiting[I]);
        end;
      if Fds[0].revents <> 0 then
      begin
        FLastActivity := GetTickCount64;
        ReadClient;
        ParseInput;
        for I := FStreams.Count - 1 downto 0 do
          if TStream(FStreams[I]).HeadersSent then
            Flush(TStream(FStreams[I]));
      end;
      CheckTimeouts;
    end;
    GoAway(E_NO_ERROR);
  except
    on E: EHttp2 do
    begin
      try
        GoAway(E.Code);
      except
        on EStreamError do ; // o cliente já saiu; o erro original segue abaixo
      end;
      raise;
    end;
    on EStreamError do
      ; // o cliente fechou a conexão durante uma escrita
  end;
end;
{$ELSE}
begin
  raise EHttp2.CreateCode(E_INTERNAL, 'HTTP/2 disponível apenas em sistemas Unix');
end;
{$ENDIF}

initialization
  BuildHuffman;

end.
