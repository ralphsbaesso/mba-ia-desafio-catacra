# F07 — Cancelamento de evento · Contrato

O que o avaliador exercita. Não depende de F05, F06 nem F08.

## Pré-requisitos

- `./bin/up` executado (no worktree da wave paralela, antes de qualquer comando: criar o arquivo `.env` com as linhas `COMPOSE_PROJECT_NAME=catraca-f07` e `WEB_PORT=3007`, que o Docker Compose lê em `up`, `exec`, `run` e `build`, e fazer `export WEB=http://localhost:3007`); `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}` responde.
- `source script/web.sh` (funções descritas no contrato de F02), usado em I-F07-07.
- Contas da seed (ver [ARQUITETURA](../ARQUITETURA.md)): organizador A, organizador B e participante.
- Os comandos abaixo rodam Ruby dentro do container: `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner -` lê o script da entrada padrão.
- Trecho `SETUP`, usado no início dos scripts (cria um evento publicado do organizador A, com lotação 5 e preço R$ 50,00):

```ruby
o = User.find_by!(email_address: "organizador.a@catraca.test")
e = o.events.create!(name: "F07 #{SecureRandom.hex(3)}", starts_at: 30.days.from_now, venue: "Bar", capacity: 5, price_cents: 5000)
e.update!(status: "published", published_at: Time.current)
buy = ->(card) { Tickets::Purchase.call(event_public_id: e.public_id, buyer_email: "f07@example.com", card_number: card, channel: "storefront").ticket }
```

## Itens verificáveis

**I-F07-01 — Cancelar pela página de gestão.** Como A, crie e publique um evento pela interface e confira que ele aparece em `$WEB/`. Na página de gestão, acione **Cancelar evento** e confirme.
Esperado: volta para a página de gestão com **Este evento foi cancelado**; `curl -s $WEB/` não contém mais o nome do evento.

**I-F07-02 — Irreversível.** Na página de gestão do evento cancelado em I-F07-01.
Esperado: não há formulário de edição, nem botão de publicar, nem botão **Cancelar evento**. E, com o script abaixo (troque `NOME` pelo nome do evento), a saída é `false false cancelled`:

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
e = Event.find_by!(name: "NOME")
puts [e.update(name: "Outro"), Events::Cancel.call(e).success?, e.reload.status].join(" ")
RUBY
```

**I-F07-03 — Rascunho não cancela.** Como A, crie um evento sem publicar.
Esperado: a página de gestão não mostra **Cancelar evento**. E o script abaixo imprime `false not_cancellable draft`:

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
o = User.find_by!(email_address: "organizador.a@catraca.test")
e = o.events.create!(name: "F07 rascunho", starts_at: 30.days.from_now, venue: "Bar", capacity: 5, price_cents: 5000)
r = Events::Cancel.call(e)
puts [r.success?, r.error, e.reload.status].join(" ")
RUBY
```

**I-F07-04 — Ingressos transicionam em até 10 segundos.** Rode (leva cerca de 8 segundos):

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
# cole aqui o SETUP
ok, no = buy.("4000000000000001"), buy.("4000000000000002")
sleep 6
slow = buy.("4000000000000003")
puts [ok, no, slow].map { |t| t.reload.status }.join(" ")
t0 = Time.current
Events::Cancel.call(e)
puts [ok, no, slow].map { |t| t.reload.status }.join(" ")
puts "segundos=#{(Time.current - t0).round(2)} vagas=#{e.reload.seats_available} id=#{e.public_id} lento=#{slow.id}"
RUBY
```

Esperado: primeira linha `confirmed declined pending`; segunda linha `refunded declined cancelled`; `segundos` menor que 10; `vagas=0`. Guarde `id` e `lento`.

**I-F07-05 — Resposta tardia do gateway não muda nada.** Espere 45 segundos depois de I-F07-04 e rode (troque `LENTO` pelo valor guardado):

```bash
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner - <<'RUBY'
t = Ticket.find(LENTO)
puts t.status
GatewayResponseJob.perform_now(t.id, true)
puts t.reload.status
RUBY
```

Esperado: `cancelled` nas duas linhas (a primeira prova o job agendado do cartão lento; a segunda, uma resposta aprovada forçada).

**I-F07-06 — Vagas zero e sem compra.** Com o `id` de I-F07-04:

```bash
curl -s -o /dev/null -w "%{http_code}\n" $WEB/events/ID
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts Tickets::Purchase.call(event_public_id: "ID", buyer_email: "x@example.com", card_number: "4000000000000001", channel: "storefront").error'
```

Esperado: `404` (a página pública não oferece compra) e `event_not_available`.

**I-F07-07 — Só o dono cancela.** Como A, crie e publique um evento e guarde o id público em `E`. Depois:

```bash
web_login /tmp/ob organizador.b@catraca.test catraca123; web_login /tmp/pa participante@catraca.test catraca123
web_status /tmp/ob /organizer/events/$E
web_post /tmp/ob /organizer/events /organizer/events/$E/cancellation
web_status /tmp/pa /organizer/events/$E
web_post /tmp/pa / /organizer/events/$E/cancellation
curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" $WEB/organizer/events/$E
docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner "puts Event.find_by!(public_id: '$E').status"
```

Esperado: `404` nas quatro primeiras linhas (o `POST` direto usa o token CSRF de uma página a que cada perfil tem acesso), sem botão de cancelar nem dados do evento no corpo; o visitante recebe `302`/`303` para `$WEB/session/new` (a URL pode trazer `?return_to=…`); o status continua `published` e o evento segue na vitrine.

**I-F07-08 — Gates.** `./bin/gates`.
Esperado: código de saída 0, com `test/services/events/cancel_test.rb` e `test/integration/organizer/cancellations_test.rb` entre os testes executados.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F07-01 | I-F07-01, I-F07-02, I-F07-03 |
| CA-F07-02 | I-F07-04 |
| CA-F07-03 | I-F07-05 |
| CA-F07-04 | I-F07-04, I-F07-06 |
| CA-F07-05 | I-F07-07, I-F07-08 |
| CX-09 | I-F07-04, I-F07-05 |
| CX-10 | I-F07-01, I-F07-02, I-F07-06 |
