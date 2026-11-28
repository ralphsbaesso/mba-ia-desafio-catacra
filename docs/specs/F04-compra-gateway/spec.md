# F04 — Compra, vagas e gateway: spec

## Objetivo

Permitir que o participante compre um ingresso na vitrine, com a lotação garantida sob concorrência, a resposta assíncrona do gateway simulado e a página "Meus ingressos". Esta feature entrega o núcleo de domínio (`Ticket`, `Tickets::Purchase`, vagas) que F05 a F08 consomem.

## Regras cobertas

R03 (preço vigente e lotação mínima), R05, R06, R07, R08, R09.

## Consome

- F02: `Current.user`, `require_authentication`, papel `participant`.
- F03: `Event` (`status`, `capacity`, `price_cents`, `public_id`), `Event.on_sale`, página pública `events/show` com o partial vazio `events/_purchase.html.erb`, `Organizer::EventsController#update`.

## Provê

- Modelo `Ticket` conforme [ARQUITETURA](../ARQUITETURA.md), com `enum :status` em string (predicados `pending?`, `confirmed?`, `declined?`, `cancelled?`, `refunded?` e escopos de mesmo nome), `Ticket::STATUS_LABELS` (rótulos em português) e `Ticket#checked_in?`.
- `Event#seats_occupied` e `Event#seats_available` (zero quando `cancelled`) e o escopo `Event.with_seat_counts`, que traz a contagem de ocupadas agrupada para listagens: a definição única de R05. `Event has_many :tickets`; `User has_many :tickets`.
- `Tickets::Purchase.call(event_public_id:, buyer_email:, card_number:, channel:, user: nil)` → `Result` com `ticket`, `error` e `success?`.
- `PaymentGateway::Simulated.response_for(card_number)` → `approved` e `delay`.
- `GatewayResponseJob` e `Ticket#apply_gateway_response!(approved)`.
- Rotas `POST /events/:event_public_id/purchases` (`purchases` aninhado em `resources :events, param: :public_id`; o controller lê `params[:event_public_id]`) e `GET /tickets`.
- Validação de lotação mínima na edição do evento.
- Preparação da wave paralela: rotas de F05, F06 e F07 pré-declaradas em `config/routes.rb` (`check_ins` e `cancellation` no evento do organizador; namespace `api/partner` com `events`, `purchases` e `tickets`) com teste de roteamento; e `test/support/builders.rb`, carregado pelo `test_helper`, com `create_organizer`, `create_participant`, `create_event(organizer: nil, status: "published", **attrs)` e `create_ticket(event:, status: "confirmed", **attrs)` (aceita `price_cents`, `checked_in_at`, `code`, `buyer_email`, `channel` e `user`). O login nos testes usa o `sign_in_as` do gerador de autenticação (F02), sem duplicar. F05 a F08 não editam `builders.rb`: ajudantes próprios ficam em `test/support/<feature>_helpers.rb`. Parâmetros das rotas pré-declaradas: `params[:event_public_id]` em `check_ins` e `cancellation`; `:event_id` e `:ticket_id` na API.

## Decisões técnicas

### Ordem de validação em `Tickets::Purchase`

1. **Requisição**: antes de qualquer regexp, `buyer_email.is_a?(String)` e `card_number.is_a?(String)` (número, array, objeto, booleano ou nulo são inválidos, sem levantar exceção); `buyer_email` no formato `URI::MailTo::EMAIL_REGEXP`; `card_number` com exatamente 16 dígitos (`/\A\d{16}\z/`); `channel` em `storefront` ou `partner`. Falha → `:invalid_request`, sem tocar no banco.
2. **Evento**: `Event.on_sale.fetch_by_public_id!(event_public_id)` (F03, único caminho de carga por id público). `ActiveRecord::RecordNotFound` (inexistente, rascunho, cancelado ou id malformado, inclusive de outro tipo) → `:event_not_available`.
3. **Vaga**, dentro do bloqueio (abaixo). Sem vaga → `:sold_out`.

### Bloqueio pessimista (R07)

```ruby
event.with_lock do                      # SELECT ... FOR UPDATE; recarrega o evento
  next failure(:event_not_available) unless event.published?
  next failure(:sold_out) if event.seats_available <= 0
  ticket = event.tickets.create!(...)   # status pending, price_cents: event.price_cents
  GatewayResponseJob.set(wait: delay.seconds).perform_later(ticket.id, approved)
end
```

- O estado do evento é relido **depois** de obter o bloqueio: cobre publicação, cancelamento e mudança de lotação concorrentes.
- Dentro do bloqueio, `seats_occupied` é sempre um `COUNT` novo no banco (`tickets.where(status: %w[pending confirmed]).count`); não há contador em cache. Fora dele, listagens usam `Event.with_seat_counts` (uma consulta agrupada, sem N+1), e `seats_occupied` aproveita o valor já carregado pelo escopo.
- Compras de eventos diferentes não se bloqueiam.

### Lotação mínima na edição (R03)

`Organizer::EventsController#update` passa a gravar dentro de `event.with_lock`. O modelo `Event` ganha a validação `capacity >= seats_occupied`, com a mensagem "não pode ser menor que as vagas ocupadas". Com o bloqueio, uma compra simultânea não passa entre a contagem e a gravação.

### Identificadores

- `public_id`: `"tkt_" + SecureRandom.alphanumeric(10).downcase`.
- `code`: 8 caracteres sorteados com `SecureRandom` do alfabeto `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (sem `0`, `O`, `1`, `I`).
- Ambos têm índice único. A criação tenta até 5 vezes: em `ActiveRecord::RecordNotUnique`, sorteia de novo dentro de um savepoint (`transaction(requires_new: true)`); na quinta falha, propaga o erro.

### Gateway e job

- `PaymentGateway::Simulated.response_for` aplica a tabela da ARQUITETURA pelos 4 últimos dígitos e multiplica o atraso por `GATEWAY_DELAY_SCALE`.
- O job é enfileirado **dentro da transação da compra** (`GatewayResponseJob.set(wait: delay.seconds).perform_later(ticket.id, approved)`), com o adiamento de enfileiramento para depois do commit desligado (`enqueue_after_transaction_commit`). A fila fica no mesmo banco: ingresso e job são gravados juntos ou nenhum dos dois, e o worker só enxerga o job depois do commit. Falha ao enfileirar desfaz a compra; não existe ingresso `pending` sem job.
- `GatewayResponseJob` declara `retry_on StandardError, attempts: 5`. Se as tentativas se esgotam (ou o job se perde), a falha fica visível em `solid_queue_failed_executions` e a tarefa recorrente `Tickets::DeclineStalePendingJob` (a cada minuto) recusa o ingresso depois de `Ticket.stale_pending_after` (180 s na escala padrão), liberando a vaga.
- `Ticket#apply_gateway_response!(approved)` executa `Ticket.where(id:, status: "pending").update_all(status: novo, updated_at: now)`. Zero linhas afetadas é resultado normal (ingresso já saiu de `pending`), não erro. Ingresso inexistente é ignorado.
- O número do cartão não é gravado nem passado ao job; só `card_last4` fica no ingresso. `filter_parameters` inclui `/card/i`, que cobre o campo da vitrine e o `cardNumber` da API.
- Cada compra criada e cada resposta do gateway aplicada gera uma linha de log em nível info (id público do ingresso, status anterior e novo), sem número de cartão.
- Solid Queue com `polling_interval` de 0,2 s no dispatcher e 0,1 s no worker (configurado em F01).

### Web

- `PurchasesController#create` exige participante autenticado (visitante é redirecionado ao login, que depois devolve à página do evento; organizador logado é redirecionado para a página do evento com o alerta **Somente participantes podem comprar ingressos**). O campo do cartão é `purchase[card_number]`. Usa `Current.user.email_address` como `buyer_email` e `channel: "storefront"`.
- Resultado: sucesso → redireciona para `/tickets` com aviso; `:sold_out` → volta à página do evento exibindo **Ingressos esgotados**; `:invalid_request` → volta com "Número de cartão inválido"; `:event_not_available` → 404.
- `events/_purchase.html.erb`: com vaga, mostra as vagas disponíveis e, para quem está logado, o formulário com o campo do cartão e a dica **Pagamento simulado: use um número de teste de 16 dígitos**; para visitante, mostra **Entre ou crie uma conta para comprar** com links de login e cadastro que guardam o retorno para a página do evento (só caminho interno), honrado pelo login de participante e pelo cadastro. A compra enviada por visitante redireciona ao login, também guardando o retorno; sem vaga, mostra **Ingressos esgotados** no lugar do formulário. A vitrine (`/`) usa `Event.with_seat_counts` e mostra as vagas disponíveis de cada evento; quando são 0, o item mostra o literal **Ingressos esgotados**.
- `TicketsController#index` ("Meus ingressos"): `Current.user.tickets` com evento, rótulo do status e código, mais recentes primeiro.

## Arquivos principais

- `db/migrate/*_create_tickets.rb`; `app/models/ticket.rb`; `app/models/event.rb`; `app/models/user.rb`
- `app/services/tickets/purchase.rb`; `app/services/payment_gateway/simulated.rb`; `app/jobs/gateway_response_job.rb`
- `app/controllers/purchases_controller.rb`; `app/controllers/tickets_controller.rb`; `app/controllers/organizer/events_controller.rb`
- `app/views/events/_purchase.html.erb`; `app/views/tickets/index.html.erb`; `app/views/events/index.html.erb`; layout (link "Meus ingressos")
- `config/routes.rb` (rotas da feature e as pré-declaradas da W5); `config/initializers/filter_parameter_logging.rb`
- `test/support/builders.rb`; `test/test_helper.rb` (carrega `test/support`); `test/routing/routes_test.rb`
- `test/models/`, `test/services/tickets/purchase_test.rb`, `test/services/tickets/purchase_concurrency_test.rb`, `test/jobs/`, `test/integration/`

## Teste de concorrência

`purchase_concurrency_test.rb` usa `self.use_transactional_tests = false` e limpa os próprios dados no `teardown`. Cria um evento publicado de lotação 5 e dispara 30 threads. Cada thread primeiro faz o checkout da conexão (`ActiveRecord::Base.connection_pool.with_connection`) e só então espera na barreira (`Queue` ou `Concurrent::CyclicBarrier`), de modo que as 30 largam juntas já com conexão. O teste afirma antes `connection_pool.size >= 31` (o ambiente de teste roda com `DB_POOL=40`) e envolve a rodada em `Timeout.timeout(15)`, para falhar rápido em vez de travar. Afirma: exatamente 5 sucessos, 25 `:sold_out`, `event.seats_occupied == 5`. O teste repete o cenário 3 vezes em eventos novos.

## Casos de borda

- Cartão com espaços, letras, 15 ou 17 dígitos: `:invalid_request`, nenhum ingresso criado.
- `buyer_email` ou `card_number` que não seja `String` (`123`, `["a@b.com"]`, `{}`, `true`, `nil`): `:invalid_request`, sem exceção.
- Organizador logado tentando comprar: redirecionado com alerta, nenhum ingresso criado (só participante compra na vitrine).
- Falha ao enfileirar o job (erro no `perform_later`): a transação é desfeita, nenhum ingresso é criado e a vaga não fica presa.
- Evento cancelado entre a abertura da página e o envio: `:event_not_available`.
- Job executado duas vezes ou depois de outra transição: não altera nada.
- Ingresso `declined`, `cancelled` e `refunded` não ocupam vaga.

## Fora de escopo

API de parceiros (F05), check-in (F06), cancelamento (F07), painel (F08), mais de um ingresso por compra, atualização em tempo real.
