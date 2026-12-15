# Orientações para agentes — Zenith

Projeto Free Pascal/Lazarus. Fontes principais em `src`, exemplos em `demo`.
`src/deltamodel` e `src/swagger4laz` são submódulos Git com histórico próprio.

- Inspecione o estado da raiz e do submódulo relevante antes de alterar arquivos.
  Preserve o trabalho local existente; não limpe binários ou mudanças do usuário.
- Mudanças de ORM, DDL e bancos pertencem a `src/deltamodel`. Leia as orientações
  em `src/deltamodel/AGENTS.md` e o README daquele projeto.
- Compile testes em diretório temporário com `-FE` e `-FU`, evitando sobrescrever
  artefatos rastreados. Não faça commits ou atualize ponteiros de submódulos sem pedido.
- Para integração com bancos, use os containers descartáveis de
  `src/deltamodel/tests/podman/run.sh`; documentação em
  `src/deltamodel/tests/podman/README.md`. Nunca aponte os testes para bases reais.
- Registre claramente testes executados, versões de servidores e limitações.
  Teste unitário de SQL gerado não equivale a integração com servidor real.
- Documentação de uso e instruções para agentes devem acompanhar mudanças de
  comportamento; use português, mantendo identificadores técnicos originais.
- Ao alterar corpos de genéricos (ex.: `TZenithCrud<T>`), recompile com `-B`:
  o FPC pode reutilizar especializações antigas de `.ppu` em cache.
- Rotinas chamadas por métodos genéricos precisam estar na seção `interface`.
- O pool do DeltaModel faz rollback ao devolver a conexão: toda escrita feita
  com `IDeltaConnection` emprestada de `TDeltaConnectionPool` precisa de `Commit` explícito.
- Benchmarks: `bench/run.sh` (`MEMMGR=cmem` usa malloc da libc; ver `docs/benchmarks.md`). Compare só números da mesma execução.
- Testes (o runner de segurança inclui `test_zenith_jwt.pas`; o CI roda os três com `-gh -gl` e falha em vazamentos): `tests/src/test_security_runner.lpr`, `tests/src/test_sse_runner.lpr` e `tests/src/test_zenith_runner.lpr`.
- Releases: `.github/workflows/release.yml` publica o pacote completo (com submódulos) ao enviar uma tag `vX.Y.Z` (ou via Actions > Release). Exige commit na `main` com CI verde; não crie releases à mão com zips sem submódulos.
