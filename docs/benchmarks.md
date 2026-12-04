# Benchmarks — Zenith × fpWeb puro

Comparação de um servidor **fpWeb puro** (units do FPC, `bench/fpweb`) com um servidor
**Zenith** (`bench/zenith`: roteador radix, pool de threads, DeltaModel) com rotas equivalentes.
Reprodução: `bash bench/run.sh [diretório_de_saída]`. Dados brutos:
[`bench/results/2026-12-04-linux-4cpu.csv`](../bench/results/2026-12-04-linux-4cpu.csv).

## Ambiente

| Item | Valor |
|---|---|
| Data | 2026-12-04 |
| SO / CPU / RAM | Linux 6.18 (container), 4 vCPUs, 16 GB |
| Compilador | FPC 3.2.2, `-O2` |
| Gerador de carga | ApacheBench (`ab`), **na mesma máquina** que os servidores, 4 instâncias × concorrência 16, sem keep-alive |
| Parâmetros | 3 rodadas × 20 000 requisições por endpoint, após aquecimento de 8 000 requisições por endpoint |

## Rotas

| Endpoint | O que faz |
|---|---|
| `GET /plaintext` | `Hello, World!` em `text/plain` |
| `GET /json` | objeto JSON pequeno (1 campo) |
| `GET /items` | lista JSON com 50 objetos (4 campos cada) |
| `POST /echo` | lê um objeto JSON do corpo e o devolve serializado |

fpWeb usa `fpjson` (`TJSONObject`/`TJSONArray`); Zenith usa modelos `TDeltaModel`
(`ToJson`/`FromJson`).

## Resultados (média das 3 rodadas)

| Endpoint | fpWeb req/s | Zenith req/s | fpWeb CPU ms/1k req | Zenith CPU ms/1k req | p99 fpWeb | p99 Zenith |
|---|---:|---:|---:|---:|---:|---:|
| `/plaintext` | 3 668 | 28 320 | 596 | 79 | 1 020 ms | 8 ms |
| `/json` | 3 045 | 25 079 | 688 | 90 | 1 025 ms | 8 ms |
| `/items` (50 itens) | 2 152 | 7 387 | 977 | 424 | 1 036 ms | 14 ms |
| `/echo` | 2 706 | 20 783 | 752 | 117 | 1 029 ms | 8 ms |

Nenhuma requisição falhou em nenhuma rodada. Memória ociosa: fpWeb 3,9 MB (1 thread),
Zenith 4,4 MB (5 threads).

## Como ler estes números (limitações)

- **São números de uma única máquina**, com gerador de carga e servidor disputando as mesmas
  4 vCPUs, num container. Servem para comparar os dois servidores entre si **nesta** execução,
  não como desempenho absoluto. Reexecute no seu hardware.
- **O ganho vem de duas fontes misturadas:** o servidor HTTP/pool de threads do Zenith
  (melhorias e correções sobre o fpWeb, ver `src/fphttpserver.pas`) e a serialização do
  DeltaModel. Este benchmark não as separa.
- **O p99 de ~1 s do fpWeb** é consistente em todas as rotas e rodadas; o benchmark não
  investiga a causa (o fpWeb foi configurado com `Threaded := True`; outras configurações não
  foram testadas). Não deve ser extrapolado para outras cargas.
- **Sem keep-alive** (`ab` sem `-k`): mede também o custo de aceitar conexões.
- **Sem banco de dados, TLS, autenticação ou gzip.** Esses custos não estão aqui.
- **`/items` é o ponto mais fraco do Zenith** (7,4 mil req/s e ~424 ms de CPU por mil
  requisições, contra ~90 do `/json`): a construção e serialização de 50 modelos
  `TDeltaModel` por requisição domina. É candidato a otimização (streamer direto em vez de
  `TDeltaModelList.ToJson`).

## Aquecimento (lição aprendida)

Na primeira versão do script o aquecimento era de 500 requisições, apenas no endpoint
medido. O primeiro endpoint (`/plaintext`) saiu com ~5,6 mil req/s, enquanto isolado ele
faz ~30 mil: era o pool de threads ainda frio. O script agora aquece **todos** os
endpoints (`WARMUP`, padrão 8 000) antes de qualquer medição.
