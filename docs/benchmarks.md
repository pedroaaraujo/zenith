# Benchmarks — Zenith × fpWeb puro

Comparação de um servidor **fpWeb puro** (units do FPC, `bench/fpweb`) com um servidor
**Zenith** (`bench/zenith`: roteador radix, pool de threads, DeltaModel) com rotas equivalentes.
Reprodução: `[MEMMGR=cmem] bash bench/run.sh [diretório_de_saída]`. Dados brutos em
[`bench/results/`](../bench/results/).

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
| `GET /items` | lista JSON com 50 objetos (4 campos cada), construídos a cada requisição |
| `POST /echo` | lê um objeto JSON do corpo e o devolve serializado |

fpWeb usa `fpjson` (`TJSONObject`/`TJSONArray`); Zenith usa modelos `TDeltaModel`
(`ToJson`/`FromJson`).

## Resultados (média das 3 rodadas, req/s)

Dois gerenciadores de memória, aplicados **igualmente** aos dois servidores
(`MEMMGR`): o padrão do FPC e `cmem` (malloc da libc, `cmem` como primeira unit do programa).
Nenhuma requisição falhou em nenhuma rodada. Memória ociosa: fpWeb ~4 MB (1 thread),
Zenith ~4,4 MB (5 threads).

### Gerenciador de memória padrão do FPC

| Endpoint | fpWeb | Zenith | CPU ms/1k req (fpWeb → Zenith) | p99 (fpWeb → Zenith) |
|---|---:|---:|---|---|
| `/plaintext` | 3 518 | 39 691 | 604 → 64 | 1 020 → 5 ms |
| `/json` | 3 561 | 40 371 | 642 → 67 | 1 022 → 5 ms |
| `/items` | 2 024 | 9 051 | 1 028 → 355 | 1 038 → 11 ms |
| `/echo` | 2 379 | 22 449 | 830 → 107 | 1 032 → 8 ms |

### Com `cmem`

| Endpoint | fpWeb | Zenith | CPU ms/1k req (fpWeb → Zenith) | p99 (fpWeb → Zenith) |
|---|---:|---:|---|---|
| `/plaintext` | 11 339 | 58 823 | 236 → 38 | 3 → 3 ms |
| `/json` | 14 390 | 57 586 | 216 → 39 | 2 → 5 ms |
| `/items` | 7 945 | 14 112 | 398 → 238 | 3 → 8 ms |
| `/echo` | 9 890 | 51 692 | 260 → 48 | 3 → 5 ms |

## O gerenciador de memória é o maior fator

Trocar só o gerenciador de memória (sem mudar nenhuma linha de código dos servidores) levou o
`/items` do Zenith de ~7,9 para ~13,2 mil req/s num A/B intercalado (5 rodadas, +65%) e o
fpWeb de ~2 para ~8 mil req/s (este último entre duas execuções, mas com diferença muito maior que o ruído). O p99 de ~1 s do fpWeb, que aparecia em todas as rotas, **sumiu**
(~3 ms): ele era contenção do gerenciador de memória padrão do FPC sob várias threads.
Cada requisição de `/items` faz centenas de alocações pequenas (50 modelos × campos).

Recomendação para aplicações Zenith em Unix: colocar `cmem` como **primeira** unit do `uses`
do programa (`program … uses cmem, cthreads, …`). Ressalvas: exige libc (Unix; não existe no
Windows), e é incompatível com `heaptrc` (o CI de vazamentos compila sem `cmem`).

## Otimização da serialização JSON (DeltaModel)

> **Estado:** a mudança está em `src/deltamodel` (repositório próprio). Ela é entregue como
> patch em [`docs/patches/deltamodel-serializacao-json.patch`](patches/deltamodel-serializacao-json.patch)
> (aplicar com `git -C src/deltamodel apply ../../docs/patches/deltamodel-serializacao-json.patch`)
> e **ainda não foi commitada no submódulo**. Os CSVs `*-otimizado.csv` foram gerados com o patch
> aplicado; `*-baseline.csv` sem ele. Os testes novos (`test_json_format_runner.lpr`) só existem
> no submódulo depois de aplicar o patch.

Perfil do `/items` (callgrind): ~51% do handler era construir/liberar os modelos e ~38%
serializar; dentro da serialização, `AppendFloat` e `AppendString` pesavam ~26% cada. Em
`DeltaModel.JsonStreamer` e `DeltaModel.Fields`:

- strings copiadas em blocos (só caracteres especiais interrompem a corrida);
- inteiros escritos direto no buffer, sem alocar string;
- caminho rápido em `DeltaFormatFloatFixed` para valores "limpos" (|v| < 1e6, a menos de 1e-6
  de uma grade de ≤ 8 casas) e fallback para a implementação original
  (`DeltaFormatFloatFixedReference`) em todo o resto, incluindo empates de arredondamento.

Medido isoladamente (50 modelos): `ToJson` 40 → 26 µs/req (−35%); handler completo
(construir + serializar + liberar) 99 → 88 µs/req. No A/B HTTP intercalado (5 rodadas, fpc heap)
o `/items` ficou em média ~8,2 → ~8,6 mil req/s (+5%, dentro do ruído; 4 de 5 rodadas a favor):
a serialização é só uma parte pequena do custo por requisição, o resto é construção/liberação
dos modelos e alocação.
A equivalência de saída é garantida por teste diferencial (800 mil valores, contra a
implementação de referência) em `src/deltamodel/tests/src/test_deltamodel_json_format.pas`.

Itens ainda dominantes no `/items`: construção/destruição dos modelos (campos `TDeltaField`
baseados em `Variant`, lista de campos) — candidato a trabalho futuro.

## Como ler estes números (limitações)

- **Uma única máquina**, em container, com gerador de carga e servidor disputando as mesmas
  4 vCPUs. **A variação entre execuções separadas é grande**: `/plaintext` do Zenith saiu de
  ~28 mil a ~40 mil req/s entre execuções idênticas. Compare apenas números da **mesma**
  execução (colunas lado a lado) ou A/B intercalados; não compare tabelas de execuções
  diferentes.
- **O ganho do Zenith sobre o fpWeb mistura** o servidor HTTP/pool de threads do Zenith
  (melhorias sobre o fpWeb, ver `src/fphttpserver.pas`) e a serialização do DeltaModel. Este
  benchmark não as separa.
- **Sem keep-alive** (`ab` sem `-k`): mede também o custo de aceitar conexões.
- **Sem banco de dados, TLS, autenticação ou gzip.**
- fpWeb foi configurado com `Threaded := True`; outras configurações não foram testadas.

## Aquecimento (lição aprendida)

Na primeira versão do script o aquecimento era de 500 requisições, apenas no endpoint
medido. O primeiro endpoint (`/plaintext`) saiu com ~5,6 mil req/s, enquanto isolado ele
fazia ~30 mil: era o pool de threads ainda frio. O script agora aquece **todos** os
endpoints (`WARMUP`, padrão 8 000) antes de qualquer medição.
