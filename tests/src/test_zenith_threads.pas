{
    Zenith Framework - Testes do modo uma-thread-por-conexão
    - falha ao criar a thread recusa só aquela conexão e o servidor segue aceitando
    - centenas de conexões abertas ao mesmo tempo (em 32 bits, os 4 MB de pilha
      padrão do FPC esgotavam o espaço de endereços perto de 365 conexões)
}

{$mode objfpc}{$H+}

unit test_zenith_threads;

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ssockets, fphttpserver;

type
  TTestZenithThreads = class(TTestCase)
  private
    function Request(ASocket: TInetSocket): string;
  published
    procedure TestThreadCreationFailureKeepsAccepting;
    procedure TestManyOpenConnections;
  end;

implementation

const
  OPEN_CONNECTIONS = 450;

type
  { Falha nas primeiras FailuresLeft conexões, como o sistema faz sem recursos }
  TFailingServer = class(TFPHttpServer)
  protected
    function CreateConnectionThread(Conn: TFPHTTPConnection): TFPHTTPConnectionThread; override;
  public
    FailuresLeft: Integer;
    procedure Answer(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
      var AResponse: TFPHTTPConnectionResponse);
  end;

  TServerRunner = class(TThread)
  protected
    procedure Execute; override;
  public
    Server: TFailingServer;
    constructor Create;
    destructor Destroy; override;
    procedure WaitReady;
  end;

function TFailingServer.CreateConnectionThread(Conn: TFPHTTPConnection): TFPHTTPConnectionThread;
begin
  if FailuresLeft > 0 then
  begin
    Dec(FailuresLeft);
    raise EThread.Create('sem recursos (simulado)');
  end;
  Result := inherited CreateConnectionThread(Conn);
end;

procedure TFailingServer.Answer(Sender: TObject; var ARequest: TFPHTTPConnectionRequest;
  var AResponse: TFPHTTPConnectionResponse);
begin
  AResponse.Content := 'ok';
end;

constructor TServerRunner.Create;
begin
  Server := TFailingServer.Create(nil);
  Server.Port := 24000 + Random(4000);
  Server.UseThreadPool := False;
  Server.Threaded := True;
  Server.QueueSize := 512;
  Server.AcceptIdleTimeout := 50;
  Server.OnRequest := @Server.Answer;
  inherited Create(False);
end;

{ Fora do construtor: em Unix a thread só começa depois dele }
procedure TServerRunner.WaitReady;
var
  Deadline: QWord;
begin
  Deadline := GetTickCount64 + 5000;
  repeat
    try
      TInetSocket.Create('127.0.0.1', Server.Port).Free;
      Exit;
    except
      on ESocketError do
        Sleep(20);
    end;
  until GetTickCount64 > Deadline;
  raise Exception.Create('o servidor de teste não iniciou');
end;

destructor TServerRunner.Destroy;
begin
  Server.Active := False;
  inherited Destroy;
  Server.Free;
end;

procedure TServerRunner.Execute;
begin
  try
    Server.Active := True;
  except
    { O teste percebe pela falta de resposta }
  end;
end;

function TTestZenithThreads.Request(ASocket: TInetSocket): string;
const
  GET_ROOT: AnsiString = 'GET / HTTP/1.1'#13#10'Host: x'#13#10#13#10;
var
  Buffer: array[0..255] of AnsiChar;
  N: LongInt;
begin
  Result := '';
  ASocket.Write(GET_ROOT[1], Length(GET_ROOT));
  repeat
    N := ASocket.Read(Buffer, SizeOf(Buffer));
    if N > 0 then
      Result := Result + Copy(Buffer, 1, N);
  until N <= 0;
end;

procedure TTestZenithThreads.TestThreadCreationFailureKeepsAccepting;
var
  Runner: TServerRunner;
  Sock: TInetSocket;
  I: Integer;
begin
  Runner := TServerRunner.Create;
  try
    Runner.WaitReady;
    Sleep(50);
    Runner.Server.FailuresLeft := 3;
    for I := 1 to 4 do
    begin
      Sock := TInetSocket.Create('127.0.0.1', Runner.Server.Port);
      try
        if I <= 3 then
          AssertEquals('conexão ' + IntToStr(I) + ' recusada', 0, Pos('200 OK', Request(Sock)))
        else
          AssertTrue('servidor segue atendendo', Pos('200 OK', Request(Sock)) > 0);
      finally
        Sock.Free;
      end;
    end;
  finally
    Runner.Free;
  end;
end;

procedure TTestZenithThreads.TestManyOpenConnections;
var
  Runner: TServerRunner;
  Open: array of TInetSocket;
  I: Integer;
begin
  Runner := TServerRunner.Create;
  SetLength(Open, OPEN_CONNECTIONS);
  try
    Runner.WaitReady;
    for I := 0 to High(Open) do
      Open[I] := TInetSocket.Create('127.0.0.1', Runner.Server.Port);
    for I := High(Open) downto 0 do
      AssertTrue('conexão ' + IntToStr(I), Pos('200 OK', Request(Open[I])) > 0);
  finally
    for I := 0 to High(Open) do
      Open[I].Free;
    Runner.Free;
  end;
end;

initialization
  RegisterTest(TTestZenithThreads);

end.
