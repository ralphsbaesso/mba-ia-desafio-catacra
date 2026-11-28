# F03 — Eventos e vitrine · Spec

## Objetivo

O organizador cria, edita e publica os próprios eventos em uma página de gestão com URL própria; o visitante vê na vitrine os eventos à venda.

## Regras cobertas

- **R01** campos e validações do evento, ao criar e ao editar.
- **R02** nasce rascunho; só publicado e não cancelado aparece na vitrine.
- **R03** (parte) preço e lotação editáveis. O limite da lotação pelas vagas ocupadas entra em F04.
- **R04** página de gestão com URL própria.
- **R13** cada organizador só vê e opera os próprios eventos.

## Consome / Provê

- **Consome (F02):** `Organizer::BaseController` (`require_organizer`), `Current.user`, contas da seed, `script/web.sh`.
- **Provê:**
  - modelo `Event` (colunas em [../ARQUITETURA.md](../ARQUITETURA.md)) com `draft?`, `published?`, `cancelled?`, `editable?`, `publish!`, `to_param` = `public_id`;
  - escopo `Event.on_sale` (`status = published`);
  - `User#events` (eventos do organizador);
  - atributo virtual `Event#price` (reais) e helper `format_brl(cents)` → `R$ 100,00`;
  - área do organizador: `GET /organizer/events`, `new`, `create`, `GET/PATCH /organizer/events/:public_id`, `POST /organizer/events/:event_public_id/publication` (`resources :events, param: :public_id`; no recurso aninhado o parâmetro é `params[:event_public_id]`); `GET /organizer` redireciona para a lista;
  - vitrine em `GET /` e página pública `GET /events/:public_id` (`resources :events, only: :show, param: :public_id`);
  - partials de extensão, criados vazios: `organizer/events/_dashboard`, `_check_in`, `_cancellation` e `events/_purchase`, cada um recebendo `event:`.

## Decisões técnicas

1. **`public_id`**: `evt_` + `SecureRandom.alphanumeric(10)` em minúsculas, gerado em `before_validation` na criação, com índice único. O id numérico nunca aparece em URL.
2. **Preço em reais no formulário.** Campo de texto `event[price]`. Aceita `100`, `100,00`, `100.00` e `1.234,56`; converte com `BigDecimal` para `price_cents` (sem ponto flutuante). Texto que não seja número, mais de duas casas decimais ou valor ≤ 0 geram erro de validação no campo. Ao reexibir o formulário, mostra o valor no formato `100,00`.
3. **Data de início no futuro.** Campo `datetime-local`, interpretado no fuso da aplicação. A validação `starts_at > Time.current` roda nos contextos `create` e `:edit`; o `update` do controller salva com `context: :edit`, então editar qualquer campo de um evento cuja data já passou é rejeitado. `publish!` também exige data no futuro.
4. **Status.** `enum` em string; transição só por método: `publish!` (`draft → published`, grava `published_at`). `status` nunca vem de parâmetros de formulário. `published → cancelled` é de F07.
5. **Edição.** Permitida em `draft` e `published` (`editable?`); em `cancelled`, o formulário não é exibido e o `PATCH` responde 422 com a mensagem **Evento cancelado não pode ser editado**. O bloqueio também é validação do model (`event.update(...)` devolve `false` quando o `status` persistido é `cancelled`), para valer em qualquer caminho de escrita. O `update` e o `publish!` rodam dentro de `event.with_lock`, como manda a arquitetura.
6. **Isolamento (R13).** Todo acesso carrega por `Current.user.events.fetch_by_public_id!` (único caminho de carga por id público; id malformado dá 404 sem consultar o banco). Evento de outro organizador, ou inexistente, resulta no mesmo 404 padrão, sem nome nem números. A lista usa `Current.user.events`.
7. **Página de gestão (`show`).** Mostra nome, status (Rascunho, Publicado, Cancelado), o formulário de edição na própria página, o botão **Publicar** (só em rascunho) e renderiza, nesta ordem, `_dashboard`, `_check_in` e `_cancellation`. Erros de validação reexibem a página com 422.
8. **Vitrine.** `Event.on_sale.upcoming` (publicados que ainda não começaram) ordenado por `starts_at`; cada item mostra nome, data e hora, local e preço, com link para a página pública. Sem eventos: **Nenhum evento disponível**.
9. **Página pública.** Só para evento `on_sale`; rascunho, cancelado ou inexistente respondem 404. Mostra os dados do evento e renderiza `events/_purchase`.
10. **Tetos de validação.** `capacity <= 100_000` e `price_cents <= 100_000_000`, validados no model junto com R01.
11. **Restrições no banco.** `CHECK (capacity >= 1)`, `CHECK (price_cents > 0)`, `CHECK` dos valores de `status`, `NOT NULL` nos campos obrigatórios, FK para `users`.

## Arquivos principais

`db/migrate/*_create_events.rb`, `app/models/event.rb`, `app/models/user.rb` (`has_many :events`), `app/controllers/organizer/events_controller.rb`, `app/controllers/organizer/publications_controller.rb`, `app/controllers/events_controller.rb`, `app/helpers/money_helper.rb`, `app/views/organizer/events/{index,new,show,_form,_dashboard,_check_in,_cancellation}.html.erb`, `app/views/events/{index,show,_purchase}.html.erb`, `config/routes.rb`, `test/models/event_test.rb`, `test/integration/organizer_events_test.rb`, `test/integration/storefront_test.rb`.

## Casos de borda

- Lotação `0`, negativa, decimal ou vazia: rejeitada.
- Tetos: lotação acima de `100_000` ou preço acima de `100_000_000` centavos (R$ 1.000.000,00) são rejeitados com 422 e mensagem no campo; nenhum valor chega ao banco fora da faixa do `integer`.
- Preço `0`, `0,00`, negativo, `abc` ou `10,999`: rejeitado.
- Data exatamente agora ou no passado: rejeitada.
- Publicar evento já publicado ou cancelado: sem efeito, com mensagem de erro; nunca volta a rascunho.
- `PATCH` enviando `event[status]` ou `event[organizer_id]`: ignorado.
- Participante ou visitante em qualquer rota `/organizer/events...`: guarda de F02 (404 ou login).
- Evento publicado cuja data passou sai da listagem da vitrine, mas a página pública continua respondendo (ver `docs/pontos-em-aberto.md`).

## Fora de escopo da feature

Ingressos, vagas disponíveis e botão de compra (F04); check-in (F06); ação de cancelar (F07); painel (F08); exclusão de evento; busca e paginação.
