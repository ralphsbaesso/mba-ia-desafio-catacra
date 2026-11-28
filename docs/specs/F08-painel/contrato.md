# F08 — Painel do evento · Contrato

O que o avaliador exercita. Não depende de F05, F06 nem F07: check-in e cancelamento são simulados gravando o estado direto no banco.

## Pré-requisitos

- `./bin/up` executado (no worktree da wave paralela, antes de qualquer comando: criar o arquivo `.env` com as linhas `COMPOSE_PROJECT_NAME=catraca-f08` e `WEB_PORT=3008`, que o Docker Compose lê em `up`, `exec`, `run` e `build`, e fazer `export WEB=http://localhost:3008`); `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}` responde.
- Contas da seed (ver [ARQUITETURA](../ARQUITETURA.md)): organizador A, organizador B e participante.
- Os scripts rodam dentro do container: `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner -` lê da entrada padrão.
- O painel é lido na página de gestão do evento (`$WEB/organizer/events/<id>`), logado como organizador A. Recarregue a página depois de cada script.

## Itens verificáveis

**I-F08-01 — Painel vazio.** Como A, crie e publique pela interface um evento com lotação 5 e preço R$ 100,00 e abra a página de gestão.
Esperado: bloco de painel com os seis rótulos exatos, cada número em um elemento `data-dashboard` (`confirmed`, `pending`, `check_ins`, `seats_available`, `revenue`, `refunded`), e os valores Confirmados 0, Pendentes 0, Check-ins 0, Vagas disponíveis 5, Receita R$ 0,00, Estornados 0.

**I-F08-02 — Números batem com compras reais e preço vigente.** Rode (leva cerca de 6 segundos) e guarde o `id` impresso:

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
o = User.find_by!(email_address: "organizador.a@catraca.test")
e = o.events.create!(name: "F08 #{SecureRandom.hex(3)}", starts_at: 30.days.from_now, venue: "Bar", capacity: 5, price_cents: 10000)
e.update!(status: "published", published_at: Time.current)
buy = ->(card) { Tickets::Purchase.call(event_public_id: e.public_id, buyer_email: "f08@example.com", card_number: card, channel: "storefront").ticket }
buy.("4000000000000001")
e.update!(price_cents: 15000)
buy.("4000000000000001")
buy.("4000000000000002")
sleep 6
buy.("4000000000000003")
puts "id=#{e.public_id} " + e.tickets.order(:id).map { |t| "#{t.status}:#{t.price_cents}" }.join(" ")
d = Events::Dashboard.new(e.reload)
puts [d.confirmed, d.pending, d.check_ins, d.seats_available, d.revenue_cents, d.refunded].join(" ")
RUBY
```

Esperado: primeira linha termina em `confirmed:10000 confirmed:15000 declined:15000 pending:15000`; segunda linha `2 1 0 2 25000 0`. Antes de completar 30 segundos, a página de gestão de `id` mostra Confirmados 2, Pendentes 1, Check-ins 0, Vagas disponíveis 2, Receita R$ 250,00, Estornados 0.

**I-F08-03 — Pendente vira confirmado.** Espere 45 segundos depois de I-F08-02 e recarregue a página.
Esperado: Confirmados 3, Pendentes 0, Vagas disponíveis 2, Receita R$ 400,00.

**I-F08-04 — Check-ins.** Troque `ID` e rode:

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'Event.find_by!(public_id: "ID").tickets.where(status: "confirmed").first.update!(checked_in_at: Time.current)'
```

Esperado: a página mostra Check-ins 1 e Confirmados continua 3; Receita continua R$ 400,00.

**I-F08-05 — Lotação editada.** Na página de gestão do mesmo evento, mude a lotação de 5 para 8 e salve.
Esperado: Vagas disponíveis 5; os demais números não mudam.

**I-F08-06 — Estornados e evento cancelado.** Troque `ID` e rode (simula o resultado de um cancelamento):

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
e = Event.find_by!(public_id: "ID")
e.tickets.where(status: "confirmed").update_all(status: "refunded")
e.update_columns(status: "cancelled", cancelled_at: Time.current)
d = Events::Dashboard.new(e.reload)
puts [d.confirmed, d.pending, d.check_ins, d.seats_available, d.revenue_cents, d.refunded].join(" ")
RUBY
```

Esperado: saída `0 0 0 0 0 3`; a página mostra Confirmados 0, Pendentes 0, Check-ins 0, Vagas disponíveis 0, Receita R$ 0,00, Estornados 3.

**I-F08-07 — Só o dono vê.** Copie o endereço da página de gestão de I-F08-01 e abra como organizador B, como participante da seed e deslogado.
Esperado: B e participante recebem 404, sem nenhum rótulo nem número do painel; deslogado é levado ao login. Na lista de eventos de B, o evento não aparece.

**I-F08-08 — Gates.** `./bin/gates`.
Esperado: código de saída 0, com `test/services/events/dashboard_test.rb` e `test/integration/organizer/dashboard_test.rb` entre os testes executados.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F08-01 | I-F08-01, I-F08-02, I-F08-04, I-F08-06 |
| CA-F08-02 | I-F08-02, I-F08-03, I-F08-06 |
| CA-F08-03 | I-F08-07, I-F08-08 |
| CX-11 | I-F08-02, I-F08-03 |
| CX-12 | I-F08-01, I-F08-05 |
