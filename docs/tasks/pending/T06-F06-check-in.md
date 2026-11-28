# T06 — F06 Check-in

- **Feature:** F06 · **Wave:** W5 (paralela) · **Depende de:** T03, T04
- **Spec:** [../../specs/F06-check-in/spec.md](../../specs/F06-check-in/spec.md)
- **Plano:** [../../specs/F06-check-in/plano.md](../../specs/F06-check-in/plano.md)
- **Contrato:** [../../specs/F06-check-in/contrato.md](../../specs/F06-check-in/contrato.md)

## O que fazer

Implementar a feature F06 seguindo o plano, etapa por etapa, respeitando a spec e a [arquitetura compartilhada](../../specs/ARQUITETURA.md).
- Feature da wave paralela: branch e worktree próprios, `.env` local com projeto e porta, primeiro commit logo no início, integração por PR com merge commit. Não editar `config/routes.rb`, `test/test_helper.rb`, `test/support/builders.rb`, `docs/state.json` nem `docs/INDEX.md`.

## Pronto quando

1. Todas as etapas do plano estão feitas e `./bin/gates` passa.
2. Um avaliador de contexto separado percorreu o contrato e o relatório mais recente em `specs/F06-check-in/relatorios/` aprova todos os itens.
3. O painel de QA aprovou o código da feature.
4. `docs/state.json` aponta para o relatório mais recente e esta task foi movida para `docs/tasks/done/`.
