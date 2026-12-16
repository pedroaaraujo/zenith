{
    Zenith Framework - Testes de TCWT (RFC 8392 / COSE_Sign1 RFC 8152)
    - ida e volta de claims, base64url e tags 18/61
    - rejeição: truncamento, inversão de qualquer byte, segredo errado, assinatura
      de tamanho errado, algoritmo ausente/não suportado, payload que não é mapa
    - tempo: exp, janela de tolerância e nbf
    - exaustão de recursos antes da verificação da assinatura (contagens gigantes
      declaradas em mapas/strings, aninhamento profundo)
    Tokens forjados são montados à mão (CBOR cru) com HMAC válido quando preciso.
}

{$mode objfpc}{$H+}

unit test_zenith_cwt;

interface

uses
  Classes, SysUtils, DateUtils, fpcunit, testregistry,
  Zenith.Hash, Zenith.Env, Zenith.Exceptions, Zenith.Security.CWT;

type
  TTestZenithCwt = class(TTestCase)
  private
    function NowUnix: Int64;
    function Head(AMajor: Byte; AValue: QWord): RawByteString;
    function BStr(const S: RawByteString): RawByteString;
    function TStr(const S: string): RawByteString;
    function IntCbor(AValue: Int64): RawByteString;
    function ProtAlg(AAlg: Int64): RawByteString;
    function ClaimsMap(AExp: Int64; const AExtra: RawByteString = ''; AExtraPairs: Integer = 0): RawByteString;
    function Forge(const AProtMap, AUnprotected, APayload: RawByteString;
      const ASecret: string = ''): RawByteString;
    function ValidToken(AExp: Int64): RawByteString;
    procedure AssertRejects(const AMsg: string; const AToken: RawByteString;
      AClass: ExceptClass = nil; AGrace: Boolean = False; AMaxGrace: Int64 = 604800);
    procedure AssertRejectsFast(const AMsg: string; const AToken: RawByteString);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestRoundTripClaims;
    procedure TestBase64UrlAndTagsAccepted;
    procedure TestEmptyShortAndGarbageRejected;
    procedure TestEveryTruncationRejected;
    procedure TestEverySingleByteFlipRejected;
    procedure TestWrongSecretRejected;
    procedure TestSignatureLengthRejected;
    procedure TestAlgorithmRules;
    procedure TestPayloadMustBeMap;
    procedure TestExpirationAndGraceWindow;
    procedure TestNotBeforeInFutureRejected;
    procedure TestWrongTypedStandardClaimsRejected;
    procedure TestHugeDeclaredCountsFailFast;
    procedure TestDeepNestingFailsSafely;
    procedure TestInvalidBase64StringRejected;
    procedure TestRawTokenEndingInWhitespaceByteViaStringOverload;
  end;

implementation

const
  SECRET = '0123456789abcdef0123456789abcdef';

procedure TTestZenithCwt.SetUp;
begin
  SetEnvVariable('ZENITH_CWT_SECRET', '');
  SetEnvVariable('ZENITH_JWT_SECRET', '');
  TCWT.ClearFallbackSecrets;
  TCWT.SetSecret(SECRET);
end;

procedure TTestZenithCwt.TearDown;
begin
  TCWT.ClearFallbackSecrets;
  TCWT.SetSecret('');
end;

function TTestZenithCwt.NowUnix: Int64;
begin
  Result := DateTimeToUnix(Now, False);
end;

function TTestZenithCwt.Head(AMajor: Byte; AValue: QWord): RawByteString;
begin
  if AValue < 24 then
    Result := AnsiChar((AMajor shl 5) or AValue)
  else if AValue <= $FF then
    Result := AnsiChar((AMajor shl 5) or 24) + AnsiChar(AValue)
  else if AValue <= $FFFF then
    Result := AnsiChar((AMajor shl 5) or 25) + AnsiChar(AValue shr 8) + AnsiChar(AValue and $FF)
  else if AValue <= $FFFFFFFF then
    Result := AnsiChar((AMajor shl 5) or 26) + AnsiChar(AValue shr 24) + AnsiChar((AValue shr 16) and $FF) +
      AnsiChar((AValue shr 8) and $FF) + AnsiChar(AValue and $FF)
  else
    Result := AnsiChar((AMajor shl 5) or 27) + AnsiChar(AValue shr 56) + AnsiChar((AValue shr 48) and $FF) +
      AnsiChar((AValue shr 40) and $FF) + AnsiChar((AValue shr 32) and $FF) + AnsiChar((AValue shr 24) and $FF) +
      AnsiChar((AValue shr 16) and $FF) + AnsiChar((AValue shr 8) and $FF) + AnsiChar(AValue and $FF);
end;

function TTestZenithCwt.BStr(const S: RawByteString): RawByteString;
begin
  Result := Head(2, Length(S)) + S;
end;

function TTestZenithCwt.TStr(const S: string): RawByteString;
begin
  Result := Head(3, Length(S)) + RawByteString(S);
end;

function TTestZenithCwt.IntCbor(AValue: Int64): RawByteString;
begin
  if AValue >= 0 then
    Result := Head(0, QWord(AValue))
  else
    Result := Head(1, QWord(-1 - AValue));
end;

function TTestZenithCwt.ProtAlg(AAlg: Int64): RawByteString;
begin
  Result := Head(5, 1) + IntCbor(1) + IntCbor(AAlg);   { {1: alg} }
end;

function TTestZenithCwt.ClaimsMap(AExp: Int64; const AExtra: RawByteString; AExtraPairs: Integer): RawByteString;
begin
  { {2: "alice", 4: exp, ...extra} }
  Result := Head(5, 2 + AExtraPairs) + IntCbor(2) + TStr('alice') + IntCbor(4) + IntCbor(AExp) + AExtra;
end;

function TTestZenithCwt.Forge(const AProtMap, AUnprotected, APayload: RawByteString;
  const ASecret: string): RawByteString;
var
  Key: string;
  SigStruct, Sig: RawByteString;
begin
  Key := ASecret;
  if Key = '' then
    Key := SECRET;
  SigStruct := Head(4, 4) + TStr('Signature1') + BStr(AProtMap) + BStr('') + BStr(APayload);
  Sig := RawByteString(HMACSHA256(Key, string(SigStruct)));
  Result := Head(4, 4) + BStr(AProtMap) + AUnprotected + BStr(APayload) + BStr(Sig);
end;

function TTestZenithCwt.ValidToken(AExp: Int64): RawByteString;
begin
  Result := Forge(ProtAlg(-7), Head(5, 0), ClaimsMap(AExp));
end;

procedure TTestZenithCwt.AssertRejects(const AMsg: string; const AToken: RawByteString;
  AClass: ExceptClass; AGrace: Boolean; AMaxGrace: Int64);
var
  P: TCWTPayload;
  Raised: Boolean;
begin
  if AClass = nil then
    AClass := ECWTException;
  Raised := False;
  P := nil;
  try
    P := TCWT.ValidateToken(AToken, AGrace, AMaxGrace);
  except
    on E: Exception do
    begin
      Raised := E.InheritsFrom(AClass);
      if not Raised then
        Fail(AMsg + ': exceção inesperada ' + E.ClassName + ' (' + E.Message + ')');
    end;
  end;
  P.Free;
  AssertTrue(AMsg + ': deveria ser rejeitado', Raised);
end;

procedure TTestZenithCwt.AssertRejectsFast(const AMsg: string; const AToken: RawByteString);
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  AssertRejects(AMsg, AToken);
  AssertTrue(AMsg + ': demorou ' + IntToStr(GetTickCount64 - T0) + ' ms (esperado < 2000)',
    GetTickCount64 - T0 < 2000);
end;

procedure TTestZenithCwt.TestRoundTripClaims;
var
  P, V: TCWTPayload;
  Raw: RawByteString;
begin
  P := TCWTPayload.Create;
  try
    P.sub := 'user-42';
    P.iss := 'zenith-tests';
    P.exp := NowUnix + 600;
    P.Roles.Add('admin');
    P.Permissions.Add('orders:read');
    P.org_id := 7;
    P.SetCustomClaim('tenant', 'acme');
    Raw := TCWT.GenerateTokenRaw(P);
  finally
    P.Free;
  end;
  V := TCWT.ValidateToken(Raw);
  try
    AssertEquals('user-42', V.sub);
    AssertEquals('zenith-tests', V.iss);
    AssertEquals(7, V.org_id);
    AssertTrue(V.HasRole('admin'));
    AssertTrue(V.HasPermission('orders:read'));
    AssertEquals('acme', string(V.GetCustomClaim('tenant', '')));
  finally
    V.Free;
  end;
end;

procedure TTestZenithCwt.TestBase64UrlAndTagsAccepted;
var
  P, V: TCWTPayload;
  S: string;
  Tok: RawByteString;
begin
  P := TCWTPayload.Create;
  try
    P.sub := 'u';
    P.exp := NowUnix + 600;
    S := TCWT.GenerateTokenBase64Url(P);
  finally
    P.Free;
  end;
  V := TCWT.ValidateToken(S);
  try
    AssertEquals('u', V.sub);
  finally
    V.Free;
  end;

  Tok := ValidToken(NowUnix + 600);
  V := TCWT.ValidateToken(AnsiChar($D2) + Tok);                       { tag 18 }
  V.Free;
  V := TCWT.ValidateToken(AnsiChar($D8) + AnsiChar(61) + AnsiChar($D2) + Tok);   { tag 61 + tag 18 }
  V.Free;
  V := TCWT.ValidateToken(AnsiChar($D8) + AnsiChar(61) + Tok);        { tag 61 }
  V.Free;
end;

procedure TTestZenithCwt.TestEmptyShortAndGarbageRejected;
var
  I: Integer;
  Junk: RawByteString;
begin
  AssertRejects('vazio', '');
  AssertRejects('curto', 'abc');
  AssertRejects('texto', 'isto não é um CWT de verdade');
  RandSeed := 8392;
  for I := 1 to 300 do
  begin
    SetLength(Junk, 8 + Random(120));
    FillChar(Junk[1], Length(Junk), 0);
    Junk[1] := AnsiChar($84);   { cabeçalho plausível de array(4) }
    Junk[2 + Random(Length(Junk) - 1)] := AnsiChar(Random(256));
    AssertRejectsFast('lixo #' + IntToStr(I), Junk);
  end;
end;

procedure TTestZenithCwt.TestEveryTruncationRejected;
var
  Tok: RawByteString;
  N: Integer;
begin
  Tok := ValidToken(NowUnix + 600);
  for N := 0 to Length(Tok) - 1 do
    AssertRejectsFast('truncado em ' + IntToStr(N), Copy(Tok, 1, N));
end;

procedure TTestZenithCwt.TestEverySingleByteFlipRejected;
var
  Tok, Mut: RawByteString;
  I: Integer;
begin
  Tok := ValidToken(NowUnix + 600);
  for I := 1 to Length(Tok) do
  begin
    Mut := Tok;
    Mut[I] := AnsiChar(Byte(Mut[I]) xor $01);
    AssertRejectsFast('bit invertido no byte ' + IntToStr(I), Mut);
  end;
end;

procedure TTestZenithCwt.TestWrongSecretRejected;
begin
  AssertRejects('segredo errado',
    Forge(ProtAlg(-7), Head(5, 0), ClaimsMap(NowUnix + 600), 'ffffffffffffffffffffffffffffffff'),
    ECWTSignatureInvalid);
end;

procedure TTestZenithCwt.TestSignatureLengthRejected;
var
  Prot, Payload, Tok: RawByteString;
begin
  Prot := ProtAlg(-7);
  Payload := ClaimsMap(NowUnix + 600);
  Tok := Head(4, 4) + BStr(Prot) + Head(5, 0) + BStr(Payload) + BStr(StringOfChar('x', 31));
  AssertRejects('assinatura de 31 bytes', Tok, ECWTSignatureInvalid);
  Tok := Head(4, 4) + BStr(Prot) + Head(5, 0) + BStr(Payload) + BStr(StringOfChar('x', 64));
  AssertRejects('assinatura de 64 bytes', Tok, ECWTSignatureInvalid);
  Tok := Head(4, 4) + BStr(Prot) + Head(5, 0) + BStr(Payload) + BStr('');
  AssertRejects('assinatura vazia', Tok, ECWTSignatureInvalid);
end;

procedure TTestZenithCwt.TestAlgorithmRules;
var
  V: TCWTPayload;
begin
  { aceitos: -7 e 5 }
  V := TCWT.ValidateToken(Forge(ProtAlg(5), Head(5, 0), ClaimsMap(NowUnix + 600)));
  V.Free;
  { rejeitados mesmo com HMAC válido }
  AssertRejects('alg -1', Forge(ProtAlg(-1), Head(5, 0), ClaimsMap(NowUnix + 600)), ECWTAlgorithmNotSupported);
  AssertRejects('alg 0', Forge(ProtAlg(0), Head(5, 0), ClaimsMap(NowUnix + 600)), ECWTAlgorithmNotSupported);
  AssertRejects('alg texto RS256',
    Forge(Head(5, 1) + IntCbor(1) + TStr('RS256'), Head(5, 0), ClaimsMap(NowUnix + 600)),
    ECWTAlgorithmNotSupported);
  AssertRejects('protegido vazio', Forge('', Head(5, 0), ClaimsMap(NowUnix + 600)), ECWTAlgorithmNotSupported);
  AssertRejects('protegido sem alg',
    Forge(Head(5, 1) + IntCbor(4) + TStr('kid-1'), Head(5, 0), ClaimsMap(NowUnix + 600)),
    ECWTAlgorithmNotSupported);
  { alg só no cabeçalho NÃO protegido não conta }
  AssertRejects('alg apenas no não-protegido',
    Forge('', Head(5, 1) + IntCbor(1) + IntCbor(-7), ClaimsMap(NowUnix + 600)),
    ECWTAlgorithmNotSupported);
end;

procedure TTestZenithCwt.TestPayloadMustBeMap;
begin
  AssertRejects('payload inteiro', Forge(ProtAlg(-7), Head(5, 0), IntCbor(5)), ECWTMalformed);
  AssertRejects('payload array', Forge(ProtAlg(-7), Head(5, 0), Head(4, 0)), ECWTMalformed);
  AssertRejects('payload texto', Forge(ProtAlg(-7), Head(5, 0), TStr('x')), ECWTMalformed);
end;

procedure TTestZenithCwt.TestExpirationAndGraceWindow;
var
  V: TCWTPayload;
begin
  AssertRejects('expirado', ValidToken(NowUnix - 60), ECWTExpired);
  V := TCWT.ValidateToken(ValidToken(NowUnix - 60), True, 3600);       { dentro da janela }
  V.Free;
  AssertRejects('além da janela', ValidToken(NowUnix - 7200), ECWTExpired, True, 3600);
  AssertRejects('janela não pedida', ValidToken(NowUnix - 1), ECWTExpired, False);
end;

procedure TTestZenithCwt.TestNotBeforeInFutureRejected;
var
  Extra: RawByteString;
begin
  Extra := IntCbor(5) + IntCbor(NowUnix + 3600);   { nbf }
  AssertRejects('nbf futuro',
    Forge(ProtAlg(-7), Head(5, 0), ClaimsMap(NowUnix + 7200, Extra, 1)), ECWTException);
end;

procedure TTestZenithCwt.TestWrongTypedStandardClaimsRejected;
  function Tok(const APayload: RawByteString): RawByteString;
  begin
    Result := Forge(ProtAlg(-7), Head(5, 0), APayload);
  end;
begin
  { exp com tipo errado NÃO pode virar "sem expiração" (fail-closed) }
  AssertRejects('exp texto', Tok(Head(5, 1) + IntCbor(4) + TStr('amanhã')), ECWTMalformed);
  AssertRejects('exp bstr', Tok(Head(5, 1) + IntCbor(4) + BStr('x')), ECWTMalformed);
  AssertRejects('exp texto (chave textual)', Tok(Head(5, 1) + TStr('exp') + TStr('amanhã')), ECWTMalformed);
  AssertRejects('nbf texto', Tok(Head(5, 2) + IntCbor(4) + IntCbor(NowUnix + 600) + IntCbor(5) + TStr('x')),
    ECWTMalformed);
  AssertRejects('sub inteiro', Tok(Head(5, 2) + IntCbor(4) + IntCbor(NowUnix + 600) + IntCbor(2) + IntCbor(7)),
    ECWTMalformed);
  AssertRejects('iss inteiro', Tok(Head(5, 2) + IntCbor(4) + IntCbor(NowUnix + 600) + TStr('iss') + IntCbor(7)),
    ECWTMalformed);
  AssertRejects('roles com elemento inteiro',
    Tok(Head(5, 2) + IntCbor(4) + IntCbor(NowUnix + 600) + TStr('roles') + Head(4, 1) + IntCbor(9)),
    ECWTMalformed);
end;

procedure TTestZenithCwt.TestHugeDeclaredCountsFailFast;
var
  Prot: RawByteString;
begin
  Prot := ProtAlg(-7);
  { 1) mapa não-protegido declarando 2^32 pares, sem dados (ANTES da verificação da assinatura) }
  AssertRejectsFast('unprotected com 2^32 pares',
    Head(4, 4) + BStr(Prot) + Head(5, QWord($FFFFFFFF)) + BStr('') + BStr(StringOfChar('x', 32)));
  AssertRejectsFast('unprotected com 2^64-1 pares',
    Head(4, 4) + BStr(Prot) + Head(5, High(QWord)) + BStr('') + BStr(StringOfChar('x', 32)));
  { valor aninhado em claim desconhecida: passa por SkipValue, também antes da assinatura }
  AssertRejectsFast('unprotected com array aninhado de 2^32 itens',
    Head(4, 4) + BStr(Prot) + Head(5, 1) + IntCbor(4) + Head(4, QWord($FFFFFFFF)) + BStr('') + BStr(StringOfChar('x', 32)));
  AssertRejectsFast('unprotected com mapa aninhado de 2^32 pares',
    Head(4, 4) + BStr(Prot) + Head(5, 1) + IntCbor(4) + Head(5, QWord($FFFFFFFF)) + BStr('') + BStr(StringOfChar('x', 32)));
  { 2) cabeçalho protegido declarando 2^32 pares }
  AssertRejectsFast('protected com 2^32 pares',
    Head(4, 4) + BStr(Head(5, QWord($FFFFFFFF))) + Head(5, 0) + BStr('') + BStr(StringOfChar('x', 32)));
  { 3) bstr declarando 4 GB }
  AssertRejectsFast('bstr de 4 GB declarado',
    Head(4, 4) + BStr(Prot) + Head(5, 0) + Head(2, QWord($FFFFFFFF)) + 'abc');
  { 4) payload (assinado) com mapa de 2^32 pares }
  AssertRejectsFast('payload com 2^32 pares',
    Forge(Prot, Head(5, 0), Head(5, QWord($FFFFFFFF))));
  { 5) string de 4 GB declarada dentro do payload assinado }
  AssertRejectsFast('claim com string de 4 GB',
    Forge(Prot, Head(5, 0), Head(5, 1) + IntCbor(2) + Head(3, QWord($FFFFFFFF)) + 'abc'));
end;

procedure TTestZenithCwt.TestDeepNestingFailsSafely;
var
  Deep: RawByteString;
  I: Integer;
begin
  { claim customizado "x" com 5000 níveis de array aninhados, payload assinado }
  Deep := '';
  for I := 1 to 5000 do
    Deep := Deep + Head(4, 1);
  Deep := Deep + Head(0, 1);
  AssertRejectsFast('aninhamento de 5000 níveis',
    Forge(ProtAlg(-7), Head(5, 0), Head(5, 2) + IntCbor(4) + IntCbor(NowUnix + 600) + TStr('x') + Deep));
end;

procedure TTestZenithCwt.TestRawTokenEndingInWhitespaceByteViaStringOverload;
{ Regressão: StringToTokenBytes aplicava Trim antes de reconhecer o binário cru;
  assinatura terminada em $20/$09/$0A/$0D era truncada (falha intermitente). }
var
  FirstExp: Int64;
  Offset: Integer;
  Tok: RawByteString;
  V: TCWTPayload;
  Found: Integer;
begin
  Found := 0;
  FirstExp := NowUnix + 600;
  for Offset := 0 to 3000 do
  begin
    Tok := ValidToken(FirstExp + Offset);
    if not (Byte(Tok[Length(Tok)]) in [$20, $09, $0A, $0D]) then
      Continue;
    Inc(Found);
    V := TCWT.ValidateToken(string(Tok));
    V.Free;
    if Found >= 5 then
      Break;
  end;
  AssertTrue('encontrou tokens com assinatura terminada em branco', Found >= 3);
end;

procedure TTestZenithCwt.TestInvalidBase64StringRejected;
begin
  try
    TCWT.ValidateToken(string('@@@@ isto não é base64url @@@@')).Free;
    Fail('base64 inválido deveria ser rejeitado');
  except
    on E: ECWTException do ;
  end;
end;

initialization
  RegisterTest(TTestZenithCwt);

end.
