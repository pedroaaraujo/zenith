{
    Zenith Framework - Casos de borda de TJWT.ValidateToken
    - tokens malformados, alg inesperado ("none", HS512), assinatura adulterada
    - exp ausente/inválido/expirado (com e sem janela de tolerância), nbf futuro
    - segredo errado e payload que não é objeto JSON
    Todo token inválido deve resultar em EUnauthorized, sem vazar TPayLoad.
}

{$mode objfpc}{$H+}

unit test_zenith_jwt;

interface

uses
  Classes, SysUtils, DateUtils, fpcunit, testregistry, base64,
  Zenith.Env, Zenith.Exceptions, Zenith.Hash, Zenith.Auth.JWT;

type
  TTestZenithJwt = class(TTestCase)
  private
    function Sign(const AHeaderJson, APayloadJson: string; const ASecret: string = ''): string;
    function NowUnix: Int64;
    procedure AssertRejected(const AMsg, AToken: string; AGrace: Boolean = False);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestValidTokenAccepted;
    procedure TestMalformedTokensRejected;
    procedure TestAlgNoneRejected;
    procedure TestUnexpectedAlgRejectedEvenWithValidMac;
    procedure TestTamperedPayloadRejected;
    procedure TestWrongSecretRejected;
    procedure TestExpirationClaimRules;
    procedure TestGraceWindowBounds;
    procedure TestNotBeforeInFutureRejected;
    procedure TestPayloadMustBeJsonObject;
  end;

implementation

function EncodeStringBase64UrlSafe(const AStr: string): string;
begin
  Result := EncodeStringBase64(AStr);
  Result := StringReplace(Result, '+', '-', [rfReplaceAll]);
  Result := StringReplace(Result, '/', '_', [rfReplaceAll]);
  Result := StringReplace(Result, '=', '', [rfReplaceAll]);
end;

const
  TEST_SECRET = '0123456789abcdef0123456789abcdef';
  HDR_HS256 = '{"alg":"HS256","typ":"JWT"}';

procedure TTestZenithJwt.SetUp;
begin
  SetEnvVariable('ZENITH_JWT_ISSUER', '');
  SetEnvVariable('ZENITH_JWT_AUDIENCE', '');
  SetEnvVariable('ZENITH_JWT_SECRET', '');
  TJWT.SetSecret(TEST_SECRET);
end;

procedure TTestZenithJwt.TearDown;
begin
  TJWT.SetSecret('');
end;

function TTestZenithJwt.NowUnix: Int64;
begin
  Result := DateTimeToUnix(Now, False);
end;

function TTestZenithJwt.Sign(const AHeaderJson, APayloadJson: string; const ASecret: string): string;
var
  Key, Head, Body: string;
begin
  Key := ASecret;
  if Key = '' then
    Key := TEST_SECRET;
  Head := EncodeStringBase64UrlSafe(AHeaderJson);
  Body := EncodeStringBase64UrlSafe(APayloadJson);
  Result := Head + '.' + Body + '.' + EncodeStringBase64UrlSafe(HMACSHA256(Key, Head + '.' + Body));
end;

procedure TTestZenithJwt.AssertRejected(const AMsg, AToken: string; AGrace: Boolean);
var
  P: TPayLoad;
  Raised: Boolean;
begin
  Raised := False;
  P := nil;
  try
    P := TJWT.ValidateToken(AToken, AGrace);
  except
    on EUnauthorized do Raised := True;
  end;
  P.Free;
  AssertTrue(AMsg, Raised);
end;

procedure TTestZenithJwt.TestValidTokenAccepted;
var
  P: TPayLoad;
begin
  P := TJWT.ValidateToken(Sign(HDR_HS256, '{"sub":"u1","exp":' + IntToStr(NowUnix + 600) + '}'));
  try
    AssertEquals('u1', string(P.CustomValues['sub']));
  finally
    P.Free;
  end;
end;

procedure TTestZenithJwt.TestMalformedTokensRejected;
var
  Good: string;
begin
  Good := Sign(HDR_HS256, '{"exp":' + IntToStr(NowUnix + 600) + '}');
  AssertRejected('vazio', '');
  AssertRejected('sem pontos', 'abcdef');
  AssertRejected('duas partes', 'abc.def');
  AssertRejected('quatro partes', Good + '.extra');
  AssertRejected('payload vazio', 'abc..def');
  AssertRejected('assinatura vazia', Copy(Good, 1, LastDelimiter('.', Good)));
  AssertRejected('base64 inválido', '@@@.@@@.@@@');
end;

procedure TTestZenithJwt.TestAlgNoneRejected;
var
  Head, Body: string;
begin
  Head := EncodeStringBase64UrlSafe('{"alg":"none","typ":"JWT"}');
  Body := EncodeStringBase64UrlSafe('{"sub":"admin","exp":' + IntToStr(NowUnix + 600) + '}');
  AssertRejected('alg=none sem assinatura', Head + '.' + Body + '.');
  AssertRejected('alg=none com assinatura lixo', Head + '.' + Body + '.AAAA');
end;

procedure TTestZenithJwt.TestUnexpectedAlgRejectedEvenWithValidMac;
begin
  AssertRejected('HS512 declarado, MAC HS256 válido',
    Sign('{"alg":"HS512","typ":"JWT"}', '{"exp":' + IntToStr(NowUnix + 600) + '}'));
  AssertRejected('header sem alg',
    Sign('{"typ":"JWT"}', '{"exp":' + IntToStr(NowUnix + 600) + '}'));
end;

procedure TTestZenithJwt.TestTamperedPayloadRejected;
var
  Good, Forged: string;
  Dot1, Dot2: Integer;
begin
  Good := Sign(HDR_HS256, '{"sub":"user","exp":' + IntToStr(NowUnix + 600) + '}');
  Dot1 := Pos('.', Good);
  Dot2 := LastDelimiter('.', Good);
  Forged := Copy(Good, 1, Dot1) +
    EncodeStringBase64UrlSafe('{"sub":"admin","exp":' + IntToStr(NowUnix + 600) + '}') +
    Copy(Good, Dot2, MaxInt);
  AssertRejected('payload trocado mantendo a assinatura', Forged);
end;

procedure TTestZenithJwt.TestWrongSecretRejected;
begin
  AssertRejected('assinado com outro segredo',
    Sign(HDR_HS256, '{"exp":' + IntToStr(NowUnix + 600) + '}', 'ffffffffffffffffffffffffffffffff'));
end;

procedure TTestZenithJwt.TestExpirationClaimRules;
begin
  AssertRejected('exp ausente', Sign(HDR_HS256, '{"sub":"u"}'));
  AssertRejected('exp no passado', Sign(HDR_HS256, '{"exp":' + IntToStr(NowUnix - 10) + '}'));
  AssertRejected('exp não numérico', Sign(HDR_HS256, '{"exp":"amanhã"}'));
end;

procedure TTestZenithJwt.TestGraceWindowBounds;
var
  P: TPayLoad;
  Tok: string;
begin
  Tok := Sign(HDR_HS256, '{"exp":' + IntToStr(NowUnix - 60) + '}');
  AssertRejected('expirado sem tolerância', Tok, False);
  P := TJWT.ValidateToken(Tok, True, 3600);
  P.Free;

  Tok := Sign(HDR_HS256, '{"exp":' + IntToStr(NowUnix - 7200) + '}');
  P := nil;
  try
    P := TJWT.ValidateToken(Tok, True, 3600);
    Fail('expirado além da janela deveria ser rejeitado');
  except
    on EUnauthorized do ;
  end;
  P.Free;
end;

procedure TTestZenithJwt.TestNotBeforeInFutureRejected;
begin
  AssertRejected('nbf no futuro',
    Sign(HDR_HS256, '{"nbf":' + IntToStr(NowUnix + 3600) + ',"exp":' + IntToStr(NowUnix + 7200) + '}'));
end;

procedure TTestZenithJwt.TestPayloadMustBeJsonObject;
begin
  AssertRejected('payload array', Sign(HDR_HS256, '[1,2,3]'));
  AssertRejected('payload string', Sign(HDR_HS256, '"texto"'));
end;

initialization
  RegisterTest(TTestZenithJwt);

end.
