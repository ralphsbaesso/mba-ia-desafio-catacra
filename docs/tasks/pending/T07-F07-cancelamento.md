# T07 — F07 Cancelamento de evento

- **Feature:** F07 · **Wave:** W5 (paralela) · **Depende de:** T03, T04
- **Spec:** [../../specs/F07-cancelamento/spec.md](../../specs/F07-cancelamento/spec.md)
- **Plano:** [../../specs/F07-cancelamento/plano.md](../../specs/F07-cancelamento/plano.md)
- **Contrato:** [../../specs/F07-cancelamento/contrato.md](../../specs/F07-cancelamento/contrato.md)

## O que fazer

Implementar a feature F07 seguindo o plano, etapa por etapa, respeitando a spec e a [arquitetura compartilhada](../../specs/ARQUITETURA.md).
- Feature da wave paralela: branch e worktree próprios, `.env` local com projeto e porta, primeiro commit logo no início, integração por PR com merge commit. Não editar `config/routes.rb`, `test/test_helper.rb`, `test/support/builders.rb`, `docs/state.json` nem `docs/INDEX.md`.

## Pronto quando

1. Todas as etapas do plano estão feitas e `./bin/gates` passa.
2. Um avaliador de contexto separado percorreu o contrato e o relatório mais recente em `specs/F07-cancelamento/relatorios/` aprova todos os itens.
3. O painel de QA aprovou o código da feature.
4. `docs/state.json` aponta para o relatório mais recente e esta task foi movida para `docs/tasks/done/`.
