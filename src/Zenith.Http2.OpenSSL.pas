{
    Zenith Framework - Negociação de HTTP/2 em TLS (ALPN, RFC 7301)

    Basta incluir esta unit no programa: ela substitui o manipulador TLS padrão
    por um que oferece "h2" quando o servidor está com HTTP/2 ligado. Sem ela, os
    navegadores continuam em HTTP/1.1.
}
unit Zenith.Http2.OpenSSL;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, dynlibs, openssl, sslsockets, opensslsockets, Zenith.Http2;

type
  TZHttp2SSLHandler = class(TOpenSSLSocketHandler)
  protected
    function InitContext(NeedCertificate: Boolean): Boolean; override;
  end;

implementation

type
  TAlpnCallback = function(ssl: PSSL; out AOut: PByte; out AOutLen: Byte; AIn: PByte; AInLen: Cardinal; AArg: Pointer): LongInt; cdecl;
  TGetContext = function(ssl: PSSL): PSSL_CTX; cdecl;
  TSetAlpn = procedure(ctx: PSSL_CTX; cb: TAlpnCallback; arg: Pointer); cdecl;

const
  SSL_TLSEXT_ERR_OK = 0;
  SSL_TLSEXT_ERR_NOACK = 3;

{ AIn traz os protocolos do cliente, cada um precedido pelo tamanho }
function SelectProtocol(ssl: PSSL; out AOut: PByte; out AOutLen: Byte; AIn: PByte; AInLen: Cardinal; AArg: Pointer): LongInt; cdecl;

  function Offered(const AName: RawByteString): Boolean;
  var
    P, L: Cardinal;
  begin
    P := 0;
    while P < AInLen do
    begin
      L := AIn[P];
      if P + 1 + L > AInLen then
        Break;
      if (L = Cardinal(Length(AName))) and CompareMem(@AIn[P + 1], @AName[1], L) then
      begin
        AOut := @AIn[P + 1];
        AOutLen := L;
        Exit(True);
      end;
      Inc(P, 1 + L);
    end;
    Result := False;
  end;

begin
  if (ZenithHttp2Enabled and Offered('h2')) or Offered('http/1.1') then
    Result := SSL_TLSEXT_ERR_OK
  else
    Result := SSL_TLSEXT_ERR_NOACK;
end;

function TZHttp2SSLHandler.InitContext(NeedCertificate: Boolean): Boolean;
var
  GetContext: TGetContext;
  SetAlpn: TSetAlpn;
begin
  Result := inherited InitContext(NeedCertificate);
  if not Result then
    Exit;
  Pointer(GetContext) := GetProcAddress(SSLLibHandle, 'SSL_get_SSL_CTX');
  Pointer(SetAlpn) := GetProcAddress(SSLLibHandle, 'SSL_CTX_set_alpn_select_cb');
  if Assigned(GetContext) and Assigned(SetAlpn) then
    SetAlpn(GetContext(SSL.SSL), @SelectProtocol, nil);
end;

initialization
  TSSLSocketHandler.SetDefaultHandlerClass(TZHttp2SSLHandler);

end.
