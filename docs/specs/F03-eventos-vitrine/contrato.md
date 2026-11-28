# F03 — Eventos e vitrine · Contrato

## Pré-requisitos de ambiente

- Docker, Git e `curl`; nenhum Ruby no host. Aplicação no ar com `./bin/up` a partir do commit avaliado.
- `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}`; contas da seed com senha `catraca123`.
- `source script/web.sh` (funções descritas no contrato de F02). Sessões usadas:
  - `web_login /tmp/oa organizador.a@catraca.test catraca123` (organizador A)
  - `web_login /tmp/ob organizador.b@catraca.test catraca123` (organizador B)
  - `web_login /tmp/pa participante@catraca.test catraca123` (participante)
- Datas: `FUT=$(date -d '+30 days' +%Y-%m-%dT20:00)` e `ONTEM=$(date -d '-1 day' +%Y-%m-%dT20:00)` (no macOS, `date -v+30d` e `date -v-1d`).
- `N=$(date +%s)`; os eventos de teste usam o nome `E1-$N` para não colidir com execuções anteriores.
- Criar evento: `web_post /tmp/oa /organizer/events/new /organizer/events "event[name]=..." "event[starts_at]=..." "event[venue]=..." "event[capacity]=..." "event[price]=..."`. O redirecionamento aponta para a página de gestão; o trecho final da URL é o `public_id`.
- Os itens também podem ser feitos no navegador; o resultado esperado é o mesmo.

## Itens verificáveis

**I-F03-01 — Criar evento válido**
Passo: criar `E1-$N` com `starts_at=$FUT`, `venue=Bar do Zé`, `capacity=2`, `price=100,00`. Guardar o `public_id` em `E1`.
Esperado: redirecionamento para `/organizer/events/$E1`; `$E1` começa com `evt_`; a página de gestão mostra o nome, o local, lotação `2`, `R$ 100,00` e o status **Rascunho**.

**I-F03-02 — Criação inválida é rejeitada**
Passo: tentar criar, um caso por vez: (a) `starts_at=$ONTEM`; (b) `capacity=0`; (c) `price=0`; (d) `price=abc`; (e) `name=` vazio; (f) `capacity=99999999999`; (g) `price=99999999999`.
Esperado: em todos, status `422`, mensagem de erro no campo correspondente e nenhum evento novo na lista `/organizer/events`.

**I-F03-03 — Rascunho fora da vitrine**
Passo: `curl -s $WEB/ | grep -c "E1-$N"` e `curl -s -o /dev/null -w "%{http_code}\n" $WEB/events/$E1`.
Esperado: `0` e `404`.

**I-F03-04 — Edição na página de gestão**
Passo: `web_post /tmp/oa /organizer/events/$E1 /organizer/events/$E1 _method=patch "event[name]=E1-$N editado" "event[starts_at]=$FUT" "event[venue]=Bar do Zé" "event[capacity]=3" "event[price]=150,00"`; depois `web_get /tmp/oa /organizer/events/$E1`.
Esperado: redirecionamento para a mesma URL; a página mostra o nome novo, lotação `3` e `R$ 150,00`.

**I-F03-05 — Edição inválida é rejeitada**
Passo: `PATCH` como no I-F03-04, um caso por vez: (a) `starts_at=$ONTEM`; (b) `capacity=0`; (c) `price=-5`.
Esperado: `422` com mensagem de erro; `web_get /tmp/oa /organizer/events/$E1` continua mostrando lotação `3` e `R$ 150,00`.

**I-F03-06 — Publicar**
Passo: `web_post /tmp/oa /organizer/events/$E1 /organizer/events/$E1/publication`; depois `web_get /tmp/oa /organizer/events/$E1`, `curl -s $WEB/` e `curl -s -o /dev/null -w "%{http_code}\n" $WEB/events/$E1`.
Esperado: a página de gestão mostra **Publicado** e não mostra mais o botão **Publicar**; a vitrine lista `E1-$N editado` com data, `Bar do Zé` e `R$ 150,00`; a página pública responde `200`.

**I-F03-07 — Status não vem do formulário**
Passo: `PATCH` válido em `$E1` acrescentando `"event[status]=draft"`; depois `curl -s $WEB/ | grep -c "E1-$N"`.
Esperado: o evento continua publicado (contagem ≥ 1).

**I-F03-08 — Lista só com os próprios eventos**
Passo: `web_get /tmp/oa /organizer/events | grep -c "E1-$N"` e `web_get /tmp/ob /organizer/events | grep -c "E1-$N"`.
Esperado: `≥ 1` para A e `0` para B.

**I-F03-09 — Endereço direto de evento alheio**
Passo: `web_status /tmp/ob /organizer/events/$E1`; `web_get /tmp/ob /organizer/events/$E1 | grep -c "E1-$N"`; `web_post /tmp/ob /organizer/events /organizer/events/$E1 _method=patch "event[name]=invadido"`; `web_post /tmp/ob /organizer/events /organizer/events/$E1/publication`.
Esperado: `404`, `0`, `404` e `404`; o nome do evento visto por A não mudou.

**I-F03-10 — Participante e visitante fora da gestão**
Passo: `web_status /tmp/pa /organizer/events`; `web_status /tmp/pa /organizer/events/$E1`; `web_get /tmp/pa /organizer/events/$E1 | grep -c "E1-$N"`; `curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" $WEB/organizer/events/$E1`.
Esperado: `404`, `404`, `0`; o visitante recebe `302`/`303` para `$WEB/session/new` (a URL pode trazer `?return_to=…`).

**I-F03-11 — Evento cancelado não é editável**
Passo: `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner "Event.find_by!(public_id: '$E1').update_columns(status: 'cancelled', cancelled_at: Time.current)"`; depois `PATCH` válido em `$E1`, `web_get /tmp/oa /organizer/events/$E1` e `curl -s $WEB/ | grep -c "E1-$N"`.
Esperado: `422` com **Evento cancelado não pode ser editado**; a página de gestão mostra **Cancelado**, sem formulário de edição e sem botão **Publicar**; a vitrine dá `0`.

**I-F03-12 — Pontos de extensão**
Passo: `ls app/views/organizer/events/_dashboard.html.erb app/views/organizer/events/_check_in.html.erb app/views/organizer/events/_cancellation.html.erb app/views/events/_purchase.html.erb` e `grep -c "render" app/views/organizer/events/show.html.erb`.
Esperado: os quatro arquivos existem; `show` renderiza os três partials de gestão e `events/show` renderiza `_purchase`.

**I-F03-13 — Testes automatizados da feature**
Passo: `./bin/test test/models/event_test.rb test/integration/organizer_events_test.rb test/integration/storefront_test.rb`.
Esperado: `0 failures, 0 errors`.

## Mapeamento

| Critério do PRD | Itens |
|---|---|
| CA-F03-01 | I-F03-01, I-F03-02, I-F03-05, I-F03-13 |
| CA-F03-02 | I-F03-01, I-F03-03, I-F03-06, I-F03-07 |
| CA-F03-03 | I-F03-01, I-F03-04, I-F03-06, I-F03-11, I-F03-12 |
| CA-F03-04 | I-F03-08, I-F03-09 |
| CA-F03-05 | I-F03-03 |
| CX-02 | I-F03-01, I-F03-06, I-F03-10 |
