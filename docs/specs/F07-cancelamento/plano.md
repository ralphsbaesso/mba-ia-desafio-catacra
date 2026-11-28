# F07 — Cancelamento de evento · Plano

Branch `feature/F07-cancelamento`, em worktree próprio. Só depende de F01–F04. Spec: [spec.md](spec.md).

1. **Testes da operação (vermelho).** Escrever `test/services/events/cancel_test.rb`: publicado vira `cancelled` com `cancelled_at`; `confirmed → refunded`; `pending → cancelled`; `declined` intacto; rascunho devolve `:not_cancellable` e já cancelado devolve `:already_cancelled`; `seats_available` vira 0.
   Verificar: os testes falham por falta de `Events::Cancel`.
2. **`Events::Cancel`.** Implementar com `event.with_lock`: devolver `:already_cancelled` se já cancelado e `:not_cancellable` se não for `published?`, gravar `status` e `cancelled_at` numa única gravação fora do contexto `:edit`, e transicionar os ingressos na ordem `pending → cancelled` e depois `confirmed → refunded`.
   Verificar: testes da etapa 1 passam.
3. **Resposta tardia do gateway.** Teste: compra pendente, cancela, executa `GatewayResponseJob.perform_now(ticket.id, true)` e `(ticket.id, false)`; o ingresso continua `cancelled`.
   Verificar: teste passa sem alterar o job.
4. **Concorrência.** Teste com threads reais (fora de transação de teste): cancelamento disputando com compras no mesmo evento; ao final não existe ingresso `pending` nem `confirmed` no evento cancelado. Segundo teste: dois cancelamentos simultâneos, um sucesso e um `:already_cancelled`.
   Verificar: passa em 10 execuções seguidas.
5. **Controller.** `Organizer::CancellationsController#create`, para a rota `POST /organizer/events/:event_public_id/cancellation` (o evento é carregado por `Current.user.events.fetch_by_public_id!(params[:event_public_id])`) já declarada.
   Verificar: teste de integração — dono cancela e é redirecionado com **Este evento foi cancelado**; outro organizador e participante recebem 404; visitante vai para o login; em todos os casos de negação o evento continua `published`.
6. **Página de gestão.** Preencher `_cancellation.html.erb`: botão **Cancelar evento** com confirmação quando `published`; texto **Este evento foi cancelado** quando `cancelled`; nada quando `draft`.
   Verificar: teste de integração confere a presença e a ausência do botão em cada status.
7. **Irreversibilidade na interface.** Teste de integração: depois de cancelar, a página de gestão não tem formulário de edição nem botão de publicar; `PATCH` no evento e `POST` em `publication` não alteram nada; novo `POST` em `cancellation` responde com o aviso neutro **Este evento já foi cancelado.**
   Verificar: testes passam; se F03 deixou alguma brecha, corrigir no model `Event`.
8. **Vitrine.** Teste de integração: evento cancelado não aparece em `GET /` e `GET /events/:public_id` não oferece compra; `Tickets::Purchase` responde `:event_not_available`.
   Verificar: testes passam.
9. **Gates e contrato.** Rodar `./bin/gates` e percorrer o [contrato](contrato.md) com o app no ar.
   Verificar: gates com código 0 e todos os itens do contrato atendidos.
