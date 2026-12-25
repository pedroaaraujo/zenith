{
    Zenith Framework - Testes de HTTP/2
    - HPACK com os exemplos oficiais da RFC 7541 (Apêndice C)
    - Servidor real na mesma porta: HTTP/1.1, HTTP/2, corpo, cancelamento e abusos
}
unit test_zenith_http2;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ssockets, fphttpclient, fphttpserver, Zenith.Http2;

type
  TTestHttp2 = class(TTestCase)
  private
    FSock: TInetSocket;
    FDecoder: TZHpackDecoder;
    procedure Connect;
    procedure Send(AType, AFlags: Byte; AId: LongWord; const P: RawByteString);
    { Próximo quadro que não seja de controle da conexão; tipo -1 = conexão fechada }
    procedure Next(out AType, AFlags: Integer; out AId: LongWord; out P: RawByteString);
    procedure Request(AId: LongWord; const AMethod, APath, AExtra: RawByteString; AEnd: Boolean);
    { Lê a resposta inteira de um stream: status + corpo; 'RST n' se foi cancelada }
    function Response(AId: LongWord): RawByteString;
    procedure ExpectGoAway(ACode: LongWord);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestHpackRfcExamples;
    procedure TestHpackRejectsInvalidBlocks;
    procedure TestHttp11OnSamePort;
    procedure TestGetPostHeadAndNoContent;
    procedure TestLargeBodiesBothWays;
    procedure TestWindowIsRespected;
    procedure TestSlowRequestDoesNotBlockOthers;
    procedure TestStreamingResponse;
    procedure TestRejectsForgedHeaders;
    procedure TestRejectsBodyAboveLimit;
    procedure TestContentLengthMustMatch;
    procedure TestProtocolErrorsCloseConnection;
    procedure TestRapidResetIsStopped;
    procedure TestDisabledKeepsHttp11Only;
  end;

implementation

const
  PORT = 24871;
  PORT_OFF = 24872;

type
  TServer = class(TFPHttpServer)
  protected
    procedure Echo(Sender: TObject; var ARequest: TFPHTTPConnectionRequest; var AResponse: TFPHTTPConnectionResponse);
  end;

  TServerThread = class(TThread)
  public
    Server: TServer;
    constructor Create(APort: Word; AHttp2: Boolean);
    destructor Destroy; override;
    procedure Execute; override;
  end;

var
  GOn, GOff: TServerThread;

procedure TServer.Echo(Sender: TObject; var ARequest: TFPHTTPConnectionRequest; var AResponse: TFPHTTPConnectionResponse);
const
  RAW = 'HTTP/1.1 200 OK'#13#10'Content-Type: text/event-stream'#13#10'Connection: keep-alive'#13#10#13#10'data: 1'#10#10;
  PART = 'data: 2'#10#10;
var
  S: TSocketStream;
begin
  case ARequest.PathInfo of
    '/slow': Sleep(700);
    '/empty': begin AResponse.Code := 204; Exit; end;
    '/big': begin AResponse.Content := StringOfChar('b', 300000); Exit; end;
    '/length': begin AResponse.Content := IntToStr(Length(ARequest.Content)); Exit; end;
    '/stream':
      begin
        S := ARequest.Connection.Socket;
        S.WriteBuffer(RAW[1], Length(RAW));
        Sleep(300);
        S.WriteBuffer(PART[1], Length(PART));
        raise EAbort.Create('fim do fluxo');
      end;
  end;
  AResponse.Content := ARequest.Method + '|' + ARequest.URL + '|' + ARequest.GetFieldByName('X-Test') + '|' +
    ARequest.GetFieldByName('Cookie') + '|' + ARequest.RemoteAddress + '|' + ARequest.Content;
end;

constructor TServerThread.Create(APort: Word; AHttp2: Boolean);
begin
  Server := TServer.Create(nil);
  Server.Port := APort;
  Server.Threaded := True;
  Server.ThreadPoolSize := 4;
  Server.MaxRequestBodySize := 1024 * 1024;
  Server.AcceptIdleTimeout := 50;
  Server.Http2 := AHttp2;
  Server.OnRequest := @Server.Echo;
  inherited Create(False);
end;

destructor TServerThread.Destroy;
begin
  Server.Active := False;
  inherited Destroy;
  Server.Free;
end;

procedure TServerThread.Execute;
begin
  Server.Active := True;
end;

function BE(AValue: LongWord): RawByteString;
begin
  Result := Chr(AValue shr 24) + Chr((AValue shr 16) and 255) + Chr((AValue shr 8) and 255) + Chr(AValue and 255);
end;

function Hex(const S: string): RawByteString;
var
  T: string;
  I: Integer;
begin
  T := StringReplace(S, ' ', '', [rfReplaceAll]);
  Result := '';
  for I := 0 to Length(T) div 2 - 1 do
    Result := Result + Chr(StrToInt('$' + Copy(T, I * 2 + 1, 2)));
end;

procedure TTestHttp2.SetUp;
begin
  if GOn = nil then
  begin
    GOn := TServerThread.Create(PORT, True);
    GOff := TServerThread.Create(PORT_OFF, False);
    Sleep(300);
  end;
  FDecoder := TZHpackDecoder.Create;
  FSock := nil;
end;

procedure TTestHttp2.TearDown;
begin
  FreeAndNil(FSock);
  FreeAndNil(FDecoder);
end;

procedure TTestHttp2.Connect;
begin
  FreeAndNil(FSock);
  FreeAndNil(FDecoder);
  FDecoder := TZHpackDecoder.Create;
  FSock := TInetSocket.Create('127.0.0.1', PORT);
  FSock.IOTimeout := 5000;
  FSock.WriteBuffer(HTTP2_PREFACE[1], Length(HTTP2_PREFACE));
  Send(4, 0, 0, '');
end;

procedure TTestHttp2.Send(AType, AFlags: Byte; AId: LongWord; const P: RawByteString);
var
  F: RawByteString;
begin
  F := Copy(BE(Length(P)), 2, 3) + Chr(AType) + Chr(AFlags) + BE(AId) + P;
  FSock.WriteBuffer(F[1], Length(F));
end;

procedure TTestHttp2.Next(out AType, AFlags: Integer; out AId: LongWord; out P: RawByteString);

  function Get(ACount: Integer): RawByteString;
  var
    N, Done: Integer;
  begin
    SetLength(Result, ACount);
    Done := 0;
    while Done < ACount do
    begin
      N := FSock.Read(Result[Done + 1], ACount - Done);
      if N <= 0 then
        Exit('');
      Inc(Done, N);
    end;
  end;

var
  H: RawByteString;
begin
  repeat
    AType := -1; AFlags := 0; AId := 0; P := '';
    H := Get(9);
    if H = '' then
      Exit;
    AType := Ord(H[4]);
    AFlags := Ord(H[5]);
    AId := (Ord(H[6]) shl 24) or (Ord(H[7]) shl 16) or (Ord(H[8]) shl 8) or Ord(H[9]);
    P := Get((Ord(H[1]) shl 16) or (Ord(H[2]) shl 8) or Ord(H[3]));
  until not (AType in [4, 6, 8]);
end;

procedure TTestHttp2.Request(AId: LongWord; const AMethod, APath, AExtra: RawByteString; AEnd: Boolean);
begin
  Send(1, 4 or Ord(AEnd), AId, HpackEncode(':method', AMethod) + HpackEncode(':scheme', 'http') +
    HpackEncode(':path', APath) + HpackEncode(':authority', 'localhost') + AExtra);
end;

function TTestHttp2.Response(AId: LongWord): RawByteString;
var
  T, F: Integer;
  Id: LongWord;
  P: RawByteString;
  H: THttp2Headers;
begin
  Result := '';
  repeat
    Next(T, F, Id, P);
    if T < 0 then
      Exit(Result + ' [fechada]');
    if T = 1 then
    begin
      FDecoder.Decode(P, 0, H);
      AssertEquals(':status', H[0].Name);
      if Id = AId then
        Result := H[0].Value + ' ';
    end
    else if (T = 0) then
    begin
      if P <> '' then
      begin
        Send(8, 0, 0, BE(Length(P)));
        if (F and 1) = 0 then
          Send(8, 0, Id, BE(Length(P)));
      end;
      if Id = AId then
        Result := Result + P;
    end
    else if (T = 3) and (Id = AId) then
      Exit(Result + 'RST ' + IntToStr(Ord(P[4])))
    else if T = 7 then
      Exit(Result + 'GOAWAY ' + IntToStr(Ord(P[8])));
  until (Id = AId) and (T in [0, 1]) and ((F and 1) = 1);
  { TResponse.Content termina com quebra de linha }
  if (Result <> '') and (Result[Length(Result)] = #10) then
    SetLength(Result, Length(Result) - 1);
end;

procedure TTestHttp2.ExpectGoAway(ACode: LongWord);
begin
  AssertEquals('GOAWAY ' + IntToStr(ACode), Trim(Response($7FFFFFFF)));
end;

procedure TTestHttp2.TestHpackRfcExamples;
var
  H: THttp2Headers;

  function Decode(const S: string): string;
  var
    I: Integer;
  begin
    AssertTrue(FDecoder.Decode(Hex(S), 0, H));
    Result := '';
    for I := 0 to High(H) do
      Result := Result + H[I].Name + '=' + H[I].Value + ';';
  end;

const
  R1 = ':method=GET;:scheme=http;:path=/;:authority=www.example.com;';
  R2 = ':method=GET;:scheme=http;:path=/;:authority=www.example.com;cache-control=no-cache;';
  R3 = ':method=GET;:scheme=https;:path=/index.html;:authority=www.example.com;custom-key=custom-value;';
begin
  { C.3: sem Huffman, com tabela dinâmica entre os blocos }
  AssertEquals(R1, Decode('8286 8441 0f77 7777 2e65 7861 6d70 6c65 2e63 6f6d'));
  AssertEquals(R2, Decode('8286 84be 5808 6e6f 2d63 6163 6865'));
  AssertEquals(R3, Decode('8287 85bf 400a 6375 7374 6f6d 2d6b 6579 0c63 7573 746f 6d2d 7661 6c75 65'));
  { C.4: os mesmos com Huffman }
  FreeAndNil(FDecoder);
  FDecoder := TZHpackDecoder.Create;
  AssertEquals(R1, Decode('8286 8441 8cf1 e3c2 e5f2 3a6b a0ab 90f4 ff'));
  AssertEquals(R2, Decode('8286 84be 5886 a8eb 1064 9cbf'));
  AssertEquals(R3, Decode('8287 85bf 4088 25a8 49e9 5ba9 7d7f 8925 a849 e95b b8e8 b4bf'));
  { O codificador produz o que o decodificador entende, inclusive textos longos }
  FDecoder.Decode(HpackEncode('x-longo', StringOfChar('z', 5000)), 0, H);
  AssertEquals(5000, Length(H[0].Value));
end;

procedure TTestHttp2.TestHpackRejectsInvalidBlocks;
var
  H: THttp2Headers;

  procedure Refused(const S: string);
  var
    Ok: Boolean;
  begin
    Ok := False;
    try
      FDecoder.Decode(Hex(S), 0, H);
    except
      on E: EHttp2 do
        Ok := E.Code = 9;
    end;
    AssertTrue('Deveria recusar ' + S, Ok);
  end;

begin
  Refused('80');            // índice zero
  Refused('be');            // índice fora da tabela dinâmica vazia
  Refused('4005 6162');     // texto truncado
  Refused('ff ffff ffff ffff ff'); // inteiro sem fim
  Refused('3f e2 1f');      // tabela maior que a anunciada
  Refused('0001 6181 00');  // preenchimento Huffman com zeros
  AssertFalse('Acima do limite não é guardado', FDecoder.Decode(Hex('8286'), 40, H));
end;

procedure TTestHttp2.TestHttp11OnSamePort;
begin
  AssertEquals('GET|/a|||127.0.0.1|'#10, TFPHTTPClient.SimpleGet('http://127.0.0.1:' + IntToStr(PORT) + '/a'));
  AssertEquals('POST|/b|||127.0.0.1|'#10, TFPHTTPClient.SimplePost('http://127.0.0.1:' + IntToStr(PORT) + '/b'));
end;

procedure TTestHttp2.TestGetPostHeadAndNoContent;
begin
  Connect;
  Request(1, 'GET', '/x?q=1', HpackEncode('x-test', 'ok') + HpackEncode('cookie', 'a=1') + HpackEncode('cookie', 'b=2'), True);
  AssertEquals('200 GET|/x?q=1|ok|a=1; b=2|127.0.0.1|', Response(1));
  { Cabeçalho dividido em dois quadros e corpo com preenchimento }
  Send(1, 0, 3, HpackEncode(':method', 'POST') + HpackEncode(':scheme', 'http'));
  Send(9, 4, 3, HpackEncode(':path', '/p'));
  Send(0, 8, 3, #3'abc' + #0#0#0);
  Send(0, 1, 3, 'def');
  AssertEquals('200 POST|/p|||127.0.0.1|abcdef', Response(3));
  Request(5, 'HEAD', '/big', '', True);
  AssertEquals('200 ', Response(5));
  Request(7, 'DELETE', '/empty', '', True);
  AssertEquals('204 ', Response(7));
end;

procedure TTestHttp2.TestLargeBodiesBothWays;
var
  I: Integer;
begin
  Connect;
  Request(1, 'GET', '/big', '', True);
  AssertEquals(300004, Length(Response(1)));
  Request(3, 'POST', '/length', '', False);
  for I := 1 to 50 do
    Send(0, Ord(I = 50), 3, StringOfChar('u', 16384));
  AssertEquals('200 819200', Response(3));
end;

procedure TTestHttp2.TestWindowIsRespected;
var
  T, F, Total: Integer;
  Id: LongWord;
  P: RawByteString;
begin
  Connect;
  Send(4, 0, 0, #0#4 + BE(1000));
  Request(1, 'GET', '/big', '', True);
  Next(T, F, Id, P);
  AssertEquals(1, T);
  Next(T, F, Id, P);
  AssertEquals(0, T);
  AssertEquals('Só o que a janela permite', 1000, Length(P));
  Send(8, 0, 1, BE(500));
  Next(T, F, Id, P);
  AssertEquals(500, Length(P));
  Total := 1500;
  Send(8, 0, 0, BE(400000));
  Send(8, 0, 1, BE(400000));
  repeat
    Next(T, F, Id, P);
    Inc(Total, Length(P));
  until (T <> 0) or ((F and 1) = 1);
  AssertEquals(300001, Total);
end;

procedure TTestHttp2.TestSlowRequestDoesNotBlockOthers;
var
  Start: QWord;
begin
  Connect;
  Start := GetTickCount64;
  Request(1, 'GET', '/slow', '', True);
  Request(3, 'GET', '/fast', '', True);
  AssertEquals('200 GET|/fast|||127.0.0.1|', Response(3));
  AssertTrue('A rápida não espera a lenta', GetTickCount64 - Start < 500);
  AssertEquals('200 GET|/slow|||127.0.0.1|', Response(1));
end;

procedure TTestHttp2.TestStreamingResponse;
var
  T, F: Integer;
  Id: LongWord;
  P: RawByteString;
begin
  Connect;
  Request(1, 'GET', '/stream', '', True);
  Next(T, F, Id, P);
  AssertEquals(1, T);
  Next(T, F, Id, P);
  AssertEquals('O primeiro evento chega sem esperar o fim', 'data: 1'#10#10, P);
  Next(T, F, Id, P);
  AssertEquals('data: 2'#10#10, Copy(P, 1, 9));
end;

procedure TTestHttp2.TestRejectsForgedHeaders;
var
  Id: LongWord;

  procedure Refused(const APath, AExtra: RawByteString);
  begin
    Inc(Id, 2);
    Request(Id, 'GET', APath, AExtra, True);
    AssertEquals('RST 1', Response(Id));
  end;

begin
  Connect;
  Id := 1;
  Refused('/a', HpackEncode('x-test', 'a'#13#10'x-admin: 1'));
  Refused('/a HTTP/1.1'#13#10'x-admin: 1', '');
  Refused('/a b', '');
  Refused('sem-barra', '');
  Refused('/a', HpackEncode('transfer-encoding', 'chunked'));
  Refused('/a', HpackEncode('connection', 'close'));
  Refused('/a', HpackEncode('X-Test', 'maiuscula'));
  Refused('/a', HpackEncode('x test', 'espaco'));
  Refused('/a', HpackEncode(':path', '/outra'));
  Refused('/a', HpackEncode('host', 'a') + HpackEncode('host', 'b'));
  { A conexão continua servindo }
  Request(101, 'GET', '/ok', '', True);
  AssertEquals('200 GET|/ok|||127.0.0.1|', Response(101));
end;

procedure TTestHttp2.TestRejectsBodyAboveLimit;
var
  I: Integer;
begin
  Connect;
  Request(1, 'POST', '/length', HpackEncode('content-length', '2000000'), False);
  AssertEquals('413 ', Response(1));
  Request(3, 'POST', '/length', '', False);
  for I := 1 to 65 do
    Send(0, 0, 3, StringOfChar('u', 16384));
  AssertEquals('413 ', Response(3));
  Request(5, 'GET', '/ok', '', True);
  AssertEquals('200 GET|/ok|||127.0.0.1|', Response(5));
end;

procedure TTestHttp2.TestContentLengthMustMatch;
begin
  Connect;
  Request(1, 'POST', '/length', HpackEncode('content-length', '10'), False);
  Send(0, 1, 1, 'curto');
  AssertEquals('RST 1', Response(1));
end;

procedure TTestHttp2.TestProtocolErrorsCloseConnection;
begin
  Connect;
  Send(0, 1, 9, 'dados sem stream');
  ExpectGoAway(1);
  Connect;
  Request(2, 'GET', '/par', '', True);
  ExpectGoAway(1);
  Connect;
  Send(1, 0, 1, HpackEncode(':method', 'GET'));
  Send(6, 0, 0, '12345678');
  ExpectGoAway(1);
  Connect;
  Send(1, 5, 1, #$80);
  ExpectGoAway(9);
  Connect;
  Send(8, 0, 0, BE($7FFFFFFF));
  ExpectGoAway(3);
end;

procedure TTestHttp2.TestRapidResetIsStopped;
var
  I: Integer;
begin
  Connect;
  try
    for I := 0 to 400 do
    begin
      Request(I * 2 + 1, 'GET', '/slow', '', True);
      Send(3, 0, I * 2 + 1, BE(8));
    end;
  except
    on EStreamError do ; // o servidor já encerrou a conexão, como esperado
  end;
  ExpectGoAway(11);
end;

procedure TTestHttp2.TestDisabledKeepsHttp11Only;
var
  S: TInetSocket;
  Buf: array[0..255] of Char;
  N: Integer;
  T: string;
begin
  S := TInetSocket.Create('127.0.0.1', PORT_OFF);
  try
    S.IOTimeout := 5000;
    S.WriteBuffer(HTTP2_PREFACE[1], Length(HTTP2_PREFACE));
    N := S.Read(Buf, SizeOf(Buf));
    SetString(T, Buf, N);
    AssertEquals('Desligado, responde em HTTP/1.1', 'HTTP/1.1', Copy(T, 1, 8));
  finally
    S.Free;
  end;
end;

initialization
  RegisterTest(TTestHttp2);

finalization
  GOn.Free;
  GOff.Free;

end.
