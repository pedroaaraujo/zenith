# Unificação das constantes HTTP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `Zenith.Crud`, `Zenith.Core` e `Zenith.Preconditions` usam `Zenith.Constants`; `Zenith.Consts` vira shim `deprecated` com os mesmos valores.

**Architecture:** Primeiro um teste de caracterização pinça a equivalência antiga/nova; depois a migração mecânica das 3 units; por fim a marcação `deprecated` e a documentação. Sem mudança de comportamento em tempo de execução.

**Tech Stack:** Free Pascal 3.2.2 (`-Mobjfpc`), fpcunit.

**Spec:** `docs/superpowers/specs/2026-12-04-unificar-constantes-http-design.md`

## Global Constraints

- Não alterar `fphttp`, `fphttpapp`, `custweb`, `custhttpapp`, `fphttpserver`, `httproute` (fork do FCL) nem `src/deltamodel`/`src/swagger4laz`.
- `ApplicationJson` → `MIME_APPLICATION_JSON_UTF8`; `ApplicationProblemJson` → `MIME_APPLICATION_PROBLEM_JSON_UTF8` (nunca as variantes sem charset).
- Status: `StatusXxx` → `HTTP_STATUS_XXX` (mesmo valor numérico).
- Compilar com `-B`, saída em diretório temporário (`-FE`/`-FU`), como no `AGENTS.md`.
- Commits sem co-autoria; não atualizar ponteiros de submódulos.
- Comando base (`$F`): `-B -Mobjfpc -Sh -Fusrc -Fusrc/deltamodel/src -Fusrc/deltamodel/src/orm -Fusrc/deltamodel/src/orm/dialects -Fusrc/deltamodel/src/orm/drivers -Fusrc/swagger4laz -FE/tmp/zb -FU/tmp/zb`

## Review Focus

- `Content-Type` das respostas 304/412 de `Zenith.Preconditions` continua `application/problem+json; charset=utf-8` (teste na Task 1).
- Código de terceiros que usa as duas units ao mesmo tempo: sem colisão de identificadores (nomes disjuntos; teste de compilação na Task 1 usa ambas).
- Avisos `deprecated` não podem virar erro no build (CI usa `-Sh`, não `-Sew`).
- Valores de status idênticos nas duas units para todos os símbolos usados internamente (Task 1).
- Demos continuam compilando (Task 3).

---

### Task 1: Teste de equivalência (caracterização)

**Files:**
- Modify: `tests/src/test_zenith_unit.pas` (uses + novo método publicado em `TTestZenithUnit`)

**Interfaces:**
- Produces: `TTestZenithUnit.TestLegacyConstsMatchConstants`

- [ ] **Step 1:** Adicionar `Zenith.Consts, Zenith.Constants` ao `uses` de `test_zenith_unit.pas` e, ao redor do método, `{$WARN SYMBOL_DEPRECATED OFF}`.
- [ ] **Step 2:** Escrever `TestLegacyConstsMatchConstants` com `AssertEquals` para: `StatusOK`=`HTTP_STATUS_OK`, `StatusCreated`, `StatusNoContent`, `StatusNotModified`, `StatusBadRequest`, `StatusUnauthorized`, `StatusForbidden`, `StatusNotFound`, `StatusConflict`, `StatusPreconditionFailed`, `StatusUnsupportedMediaType`, `StatusUnprocessableEntity`, `StatusTooManyRequests`, `StatusInternalServerError` (cada um contra o `HTTP_STATUS_*` correspondente); `ApplicationJson`=`MIME_APPLICATION_JSON_UTF8`; `ApplicationProblemJson`=`MIME_APPLICATION_PROBLEM_JSON_UTF8`.
- [ ] **Step 3:** Rodar: `fpc $F tests/src/test_zenith_runner.lpr && /tmp/zb/test_zenith_runner -a --format=plain | grep -E "Number of|LegacyConsts"`. Esperado: 0 falhas (é teste de caracterização; deve passar já).
- [ ] **Step 4:** Commit: `test: pinça equivalência entre Zenith.Consts e Zenith.Constants`.

### Task 2: Migrar as units internas

**Files:**
- Modify: `src/Zenith.Crud.pas`, `src/Zenith.Core.pas`, `src/Zenith.Preconditions.pas`

**Interfaces:**
- Consumes: constantes `HTTP_STATUS_*`, `MIME_APPLICATION_PROBLEM_JSON_UTF8` de `Zenith.Constants`.

- [ ] **Step 1:** Em cada unit, trocar `Zenith.Consts` por `Zenith.Constants` no `uses` e renomear todo `StatusXxx` (exceto o identificador `StatusCode`) para `HTTP_STATUS_XXX`. Em `Zenith.Preconditions.pas:512` usar `MIME_APPLICATION_PROBLEM_JSON_UTF8`. Em `Zenith.Core.pas` (linhas ~24 e ~155) substituir o literal `'application/problem+json; charset=utf-8'` por `MIME_APPLICATION_PROBLEM_JSON_UTF8`.
- [ ] **Step 2:** Confirmar que não restou uso: `grep -n "Zenith.Consts\|\bStatus[A-Z][A-Za-z]*\b" src/Zenith.{Crud,Core,Preconditions}.pas` só deve listar `StatusCode`.
- [ ] **Step 3:** Recompilar e rodar os três runners (security, sse, zenith) com `-B`. Esperado: 0 erros/falhas (12/17/13 testes).
- [ ] **Step 4:** Commit: `refactor: usar Zenith.Constants nas units internas`.

### Task 3: Shim `deprecated`, docs e validação final

**Files:**
- Modify: `src/Zenith.Consts.pas`, `README.md`, `README.pt-BR.md`, `README.es-ES.md`, `docs/exceptions_and_constants.md`

- [ ] **Step 1:** Em `Zenith.Consts.pas`, acrescentar a cada constante `deprecated 'Use <substituto> de Zenith.Constants'` (status → `HTTP_STATUS_*`; tipos de mídia → `MIME_*`; `ApplicationJson` → `MIME_APPLICATION_JSON_UTF8`). Valores inalterados. Constantes sem equivalente em `Zenith.Constants` (conferir com `comm` dos nomes) ficam sem `deprecated`, listadas num comentário no topo.
- [ ] **Step 2:** Atualizar a linha de `Zenith.Consts` nos três READMEs ("legado, deprecated; use Zenith.Constants") e acrescentar uma seção "Migração" em `docs/exceptions_and_constants.md` com a tabela `StatusXxx` → `HTTP_STATUS_XXX` e a nota do charset.
- [ ] **Step 3:** Validação: recompilar com `-B` os três runners e os demos `todolist`, `order_management`, `rms_starter`, `websocket_demo`. Esperado: sem erros; avisos `deprecated` só no teste da Task 1 (suprimidos por `{$WARN}`).
- [ ] **Step 4:** Commit: `feat: deprecar Zenith.Consts em favor de Zenith.Constants`.
