# Unificação das constantes HTTP (`Zenith.Consts` → `Zenith.Constants`)

## Intenção
Ter um único vocabulário de constantes HTTP no Zenith (`Zenith.Constants`),
sem quebrar código de terceiros que ainda use `Zenith.Consts`.

## Objetivos
- `Zenith.Crud`, `Zenith.Core` e `Zenith.Preconditions` passam a usar `Zenith.Constants`.
- `Zenith.Consts` permanece como camada de compatibilidade, com os mesmos valores e símbolos `deprecated`.
- Nenhuma mudança de comportamento em tempo de execução (mesmos `Content-Type` e status).

## Não objetivos
- Remover `Zenith.Consts` agora (fica para uma versão futura).
- Alterar as units do fork do FCL (`fphttp`, `httproute` etc.) ou os submódulos.

## Anti-objetivo
Trocar `ApplicationJson` por `MIME_APPLICATION_JSON`: a unit antiga inclui
`; charset=utf-8`, a nova não. O equivalente é `MIME_APPLICATION_JSON_UTF8`
(e `MIME_APPLICATION_PROBLEM_JSON_UTF8`).

## Abordagens
1. Apagar `Zenith.Consts` — rejeitada: quebra usuários.
2. Manter as duas sem aviso — rejeitada: a duplicidade continua.
3. **Migrar o interno + manter shim `deprecated` (escolhida).**

## Design
1. Mapear `StatusXxx` → `HTTP_STATUS_XXX`; `ApplicationJson`/`ApplicationProblemJson` → variantes `_UTF8`; trocar o literal `'application/problem+json; charset=utf-8'` em `Zenith.Core` pela constante.
2. Marcar os símbolos de `Zenith.Consts` como `deprecated` apontando para o substituto.
3. Teste unitário de equivalência (status e tipos de mídia antigos vs novos).
4. Atualizar READMEs (en, pt-BR, es-ES) e `docs/`.
5. Validação: recompilar com `-B`, rodar os três runners e compilar os demos.
