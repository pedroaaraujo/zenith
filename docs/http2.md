# HTTP/2 (RFC 9113)

Desligado por padrão. Ligue com `ZENITH_HTTP2=Y` ou `Server.Http2 := True` antes de ativar o servidor.
A mesma porta continua atendendo HTTP/1.1. Rotas, middlewares e SSE não mudam.

| Situação | Como o cliente chega em HTTP/2 |
|---|---|
| Sem TLS (rede interna, proxy) | Conhecimento prévio: `curl --http2-prior-knowledge` |
| Com TLS (navegadores) | Negociação ALPN: inclua `Zenith.Http2.OpenSSL` no `uses` do programa |
| Atrás do nginx | O navegador fala com o nginx: ligue `http2 on;` nele. O Zenith pode seguir em HTTP/1.1 |

## Como funciona

Cada conexão HTTP/2 tem uma thread (`TZHttp2Session`), que separa os streams. Cada stream vira uma
requisição HTTP/1.1 num par de sockets locais e é atendido pelo mesmo pool das outras conexões.

## Limites

- 100 streams por conexão, 1024 conexões HTTP/2 por servidor.
- `ZENITH_MAX_BODY_SIZE` (413), `ZENITH_MAX_HEADER_SIZE` (431) e `ZENITH_READ_TIMEOUT_MS` (408) valem por stream.
  Conexão sem streams fecha após o mesmo tempo de leitura, no máximo 60 s.
- Cabeçalhos que forjariam outra requisição (quebra de linha, `transfer-encoding`, `connection`) são recusados.
- Cancelamento em massa de streams encerra a conexão (`ENHANCE_YOUR_CALM`).

## Fora do escopo

- Windows: ligar a opção gera erro na inicialização.
- WebSocket sobre HTTP/2 (RFC 8441): clientes usam HTTP/1.1 para WebSocket.
- `Upgrade: h2c` e server push, descontinuados.
- Servidor com `Threaded = False` atende só HTTP/1.1.

## Testes

`tests/src/test_zenith_http2.pas`, no runner `test_zenith_runner`.
