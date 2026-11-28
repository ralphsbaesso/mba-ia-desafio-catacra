# F07 — Cancelamento de evento · Spec

Wave W5 (paralela). Decisões compartilhadas: [../ARQUITETURA.md](../ARQUITETURA.md). Critérios: [PRD](../../PRD.md), seção F07.

## Objetivo

Permitir que o organizador dono cancele um evento publicado, de forma irreversível, levando os ingressos confirmados a `refunded` e os pendentes a `cancelled`, sem que respostas tardias do gateway mudem esse resultado.

## Regras cobertas

R11 (cancelamento), R05 (vagas disponíveis zero em evento cancelado), R13 (só o dono cancela).

## Consome

| De | Interface |
|---|---|
| F02 | `Organizer::BaseController` (`require_organizer`), `Current.user` |
| F03 | `Event` (`status`, `cancelled_at`, `published?`, `cancelled?`), `Event.on_sale`, página de gestão e o partial vazio `organizer/events/_cancellation.html.erb`, bloqueio de edição e de publicação quando o status não permite |
| F04 | `Ticket` (`status`), `Event#seats_available`, `Tickets::Purchase`, `GatewayResponseJob` com transição condicional (`WHERE status = 'pending'`), rota `cancellation` já declarada em `config/routes.rb`, construtores de `test/support/builders.rb` |

## Provê

- `Events::Cancel.call(event)` → resultado com `success?`; em falha, `error` igual a `:already_cancelled` (evento já cancelado) ou `:not_cancellable` (rascunho).
- `Organizer::CancellationsController#create`, para a rota `POST /organizer/events/:event_public_id/cancellation` (o evento é carregado por `params[:event_public_id]`).
- Bloco de cancelamento na página de gestão: botão **Cancelar evento** no evento publicado; aviso **Este evento foi cancelado** no evento cancelado.

## Decisões técnicas

1. **Síncrono, em uma transação.** `Events::Cancel` faz tudo dentro de `event.with_lock`: relê o evento, devolve `:already_cancelled` se já estiver cancelado e `:not_cancellable` se não for `published?`, grava `status = cancelled` e `cancelled_at` numa única gravação fora do contexto `:edit` (cancelar evento que já começou funciona) e transiciona os ingressos. Quando a resposta HTTP volta, os ingressos já estão no estado final; o prazo de 10 segundos de R11 é cumprido sem job.
2. **Ordem das transições de ingresso.** Primeiro `pending → cancelled`, depois `confirmed → refunded`, ambos com `Ticket.transition_all!(event.tickets, from:, to:, reason:)` (F04: um `UPDATE` filtrado pelo status esperado e uma linha de log agregada). Um pendente pode terminar `declined` se a varredura de pendentes de F04 vencer a corrida; os dois estados liberam a vaga (ver ARQUITETURA). O `GatewayResponseJob` não bloqueia o evento; se ele confirmar um ingresso instantes antes do primeiro `UPDATE`, o segundo o leva a `refunded`. Na ordem inversa, sobraria um ingresso `confirmed` em evento cancelado.
3. **Compras concorrentes.** `Tickets::Purchase` usa o mesmo bloqueio do evento; uma compra que disputa com o cancelamento ou termina antes (e o ingresso é cancelado junto) ou enxerga o evento cancelado e responde `:event_not_available`.
4. **Resposta tardia do gateway.** Nenhum código novo no job: a transição condicional de F04 já ignora ingresso que não está `pending`. F07 prova isso com teste.
5. **Irreversibilidade.** Não existe operação de sair de `cancelled`. `Events::Cancel` em evento já `cancelled` devolve `:already_cancelled` e em `draft` devolve `:not_cancellable`, sem alterar nada. A edição e a publicação de evento cancelado já são recusadas por F03; F07 cobre isso com teste e remove da página qualquer ação restante.
6. **Controller.** Carrega o evento por `Current.user.events.fetch_by_public_id!(params[:event_public_id])` (único caminho de carga por id público; 404 para quem não é dono). Sucesso: redireciona para a página de gestão com o aviso **Este evento foi cancelado**. O texto exato **Evento cancelado** é reservado ao resultado do check-in (`#check-in-result`, F06) e não é usado nesta feature. Evento já cancelado (clique duplo, aba desatualizada): redireciona com o aviso neutro (`notice`) **Este evento já foi cancelado.** Rascunho: redireciona com o alerta **Só é possível cancelar um evento publicado.**
7. **Confirmação.** O botão usa `data-turbo-confirm`, por ser ação irreversível.

## Arquivos principais

- `app/services/events/cancel.rb` (novo)
- `app/controllers/organizer/cancellations_controller.rb` (novo)
- `app/views/organizer/events/_cancellation.html.erb` (preenche o partial)
- `test/services/events/cancel_test.rb`, `test/integration/organizer/cancellations_test.rb` (novos)

A feature não edita `config/routes.rb`, `test/test_helper.rb` nem `test/support/builders.rb`; ajudantes de teste próprios ficam em `test/support/cancelamento_helpers.rb`.

## Casos de borda

- Evento `draft`: `:not_cancellable`; evento já `cancelled`: `:already_cancelled`. Nada muda.
- Evento sem ingressos: só o evento muda.
- Ingressos `declined` permanecem `declined`; `checked_in_at` de ingresso estornado é preservado.
- Dois cancelamentos simultâneos: o segundo espera o bloqueio e recebe `:already_cancelled`.
- Job do gateway executado depois do cancelamento, aprovando ou recusando: ingresso continua `cancelled`.
- Vitrine e página pública: o evento deixa de estar em `Event.on_sale`; some da vitrine e a página pública deixa de oferecer compra (404, mesmo tratamento do rascunho em F03).

## Fora de escopo

- Efeito do cancelamento na API de parceiros, no check-in e no painel: verificado em F09 (CX-13, CX-14, CX-15).
- Estorno em gateway real, notificação ao comprador, motivo do cancelamento.
- Cancelamento de ingresso individual.
