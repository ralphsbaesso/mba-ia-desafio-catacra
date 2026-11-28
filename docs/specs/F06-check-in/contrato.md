# F06 — Check-in: contrato

## Pré-requisitos

- Produto no ar com `./bin/up`, no modo padrão (no worktree da wave paralela, antes de qualquer comando: criar o arquivo `.env` com as linhas `COMPOSE_PROJECT_NAME=catraca-f06` e `WEB_PORT=3006`, que o Docker Compose lê em `up`, `exec`, `run` e `build`, e fazer `export WEB=http://localhost:3006`). `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}`. F01 a F04 entregues; o contrato não depende de F05, F07 nem F08.
- Contas da seed: organizador A, organizador B e participante, senha `catraca123`.
- `source script/web.sh` (funções descritas no contrato de F02). Sessões: `web_login /tmp/oa organizador.a@catraca.test catraca123`, `web_login /tmp/ob organizador.b@catraca.test catraca123`, `web_login /tmp/pa participante@catraca.test catraca123`.
- `checkin() { web_post /tmp/oa /organizer/events/$EA /organizer/events/$EA/check_ins "check_in[code]=$1" >/dev/null; web_get /tmp/oa /organizer/events/$EA | grep -A3 'id="check-in-result"'; }` faz o check-in como A e mostra o resultado; no navegador, leia a mensagem no bloco de resultado do check-in.
- Preparação: os ingressos confirmados vêm da operação real de compra de F04 (o gateway confirma o cartão final `0001` em até 5 s); o pendente e o recusado são criados direto no banco, para o contrato não depender da janela do cartão lento:

```bash
RUN="docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner"
$RUN '
  def evento(email, nome) = User.find_by!(email_address: email).events.create!(name: nome, venue: "Bar", starts_at: 30.days.from_now, capacity: 10, price_cents: 5000, status: "published", published_at: Time.current)
  def compra(ev, cartao) = Tickets::Purchase.call(event_public_id: ev.public_id, buyer_email: "c@example.com", card_number: cartao, channel: "partner").ticket.code
  a = evento("organizador.a@catraca.test", "F06 A " + SecureRandom.hex(2))
  b = evento("organizador.b@catraca.test", "F06 B " + SecureRandom.hex(2))
  puts "EA=#{a.public_id}", "EB=#{b.public_id}"
  def direto(ev, status) = ev.tickets.create!(buyer_email: "d@example.com", channel: "partner", price_cents: 5000, card_last4: "0002", status: status, public_id: "tkt_" + SecureRandom.alphanumeric(10).downcase, code: SecureRandom.alphanumeric(8).upcase).code
  puts "C_OK=#{compra(a, "4000000000000001")}", "C_OUTRO=#{compra(b, "4000000000000001")}"
  puts "C_REC=#{direto(a, "declined")}", "C_PEND=#{direto(a, "pending")}"
'
```

Guarde os valores impressos em variáveis de shell (`EA`, `EB`, `C_OK`, `C_OUTRO`, `C_REC`, `C_PEND`) e espere 6 segundos, até `C_OK` e `C_OUTRO` ficarem confirmados. Os itens são executados em ordem. A mensagem esperada é sempre a que aparece dentro de `#check-in-result`.

## Itens verificáveis

**I-F06-01 — Testes da feature.**
`./bin/test test/services/tickets/check_in_test.rb test/services/tickets/check_in_concurrency_test.rb test/integration/organizer/check_ins_test.rb`
Esperado: 0 falhas, 0 erros. Os testes cobrem as cinco mensagens, a ordem de precedência e 10 check-ins simultâneos do mesmo código com exatamente 1 liberação.

**I-F06-02 — Formulário na página de gestão.**
Como organizador A, abra `$WEB/organizer/events/$EA`.
Esperado: a página mostra o campo de código e o botão de check-in.

**I-F06-03 — Código inválido.**
No check-in de `$EA`, informe `ZZZZZZZZ`; depois informe `$C_OUTRO` (ingresso confirmado do evento de B).
Esperado, nas duas vezes: **Ingresso inválido para este evento**. `$RUN "puts Ticket.find_by!(code: '$C_OUTRO').checked_in_at.inspect"` → `nil`.

**I-F06-04 — Ingresso não confirmado.**
No check-in de `$EA`, informe `$C_REC` (recusado) e `$C_PEND` (ainda pendente).
Esperado, nas duas vezes: **Ingresso não confirmado**.

**I-F06-05 — Entrada liberada e registrada.**
No check-in de `$EA`, informe `$C_OK`.
Esperado: **Entrada liberada**. `$RUN "t = Ticket.find_by!(code: '$C_OK'); puts t.status, t.checked_in_at.present?"` → `confirmed` e `true`.

**I-F06-06 — Ingresso já utilizado.**
Informe `$C_OK` de novo; depois em minúsculas e com um espaço no fim.
Esperado, nas duas vezes: **Ingresso já utilizado**. O `checked_in_at` de I-F06-05 não muda.

**I-F06-07 — Recarregar não repete o check-in.**
Depois de I-F06-05 ou I-F06-06, recarregue a página de gestão (F5).
Esperado: o navegador não pede para reenviar formulário e nenhum check-in novo é registrado.

**I-F06-08 — Evento cancelado.**
Monte o estado direto no banco (o cancelamento é de F07) e crie antes um segundo ingresso confirmado:

```bash
$RUN "
  e = Event.find_by!(public_id: '$EA')
  t = e.tickets.create!(buyer_email: 'd@example.com', channel: 'partner', price_cents: 5000, card_last4: '0001', status: 'confirmed', public_id: 'tkt_' + SecureRandom.alphanumeric(10).downcase, code: 'CANC' + SecureRandom.alphanumeric(4).upcase)
  e.update_columns(status: 'cancelled', cancelled_at: Time.current)
  puts t.code
"
```

Como organizador A, na página de gestão de `$EA`, informe o código impresso; depois `$C_OK`; depois `ZZZZZZZZ`.
Esperado, dentro de `#check-in-result`: **Evento cancelado**; **Evento cancelado**; **Ingresso inválido para este evento**. O ingresso novo continua com `checked_in_at` nulo.

**I-F06-09 — Só o dono faz check-in.**
Antes, `$RUN "puts Event.find_by!(public_id: '$EA').tickets.where.not(checked_in_at: nil).count"` (guarde o número). Depois:

```bash
web_status /tmp/ob /organizer/events/$EA
web_post /tmp/ob /organizer/events/$EB /organizer/events/$EA/check_ins "check_in[code]=$C_PEND"
web_status /tmp/pa /organizer/events/$EA
web_post /tmp/pa / /organizer/events/$EA/check_ins "check_in[code]=$C_PEND"
curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" $WEB/organizer/events/$EA
```

Esperado: `404` nas quatro primeiras linhas (B usa o token da página do próprio evento; o participante, o da página inicial); o visitante recebe `302`/`303` para `$WEB/session/new` (a URL pode trazer `?return_to=…`). `web_get /tmp/ob /organizer/events/$EA | grep -c 'check-in-result'` → `0`. A contagem de ingressos com check-in em `$EA` não muda.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F06-01 | I-F06-03, I-F06-04, I-F06-05, I-F06-06, I-F06-08, I-F06-01 |
| CA-F06-02 | I-F06-05, I-F06-06, I-F06-07, I-F06-01 |
| CA-F06-03 | I-F06-09, I-F06-01 |
| CX-07 | I-F06-03, I-F06-04, I-F06-05 |
| CX-08 | I-F06-02, I-F06-08 |
