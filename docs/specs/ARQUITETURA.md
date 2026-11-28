# Arquitetura compartilhada

Decisões que valem para todas as features. A spec de cada feature só detalha o que é dela e referencia este documento em vez de repetir.

## Stack

- Ruby on Rails 8, em modo monolito: views ERB com Hotwire (Turbo), sem build de JavaScript.
- PostgreSQL 19.
- Solid Queue para jobs, rodando dentro do processo do Puma (plugin `solid_queue`) e usando o mesmo banco da aplicação.
- Autenticação nativa do Rails 8 (`has_secure_password` e sessão em cookie assinado, com tabela `sessions`).
- Minitest, RuboCop (`rubocop-rails-omakase`) e Brakeman.
- Tudo roda em Docker Compose. A máquina do avaliador só tem Docker, Git e Node.js; nenhum comando do projeto exige Ruby no host.

## Ambiente

| Item | Valor |
|---|---|
| Produto (`$WEB`) | `http://localhost:3000` (porta do host configurável por `WEB_PORT`) |
| API de parceiros (`$API`) | `http://localhost:3000` |
| Projeto Compose | `catraca` (sobrescrevível por `COMPOSE_PROJECT_NAME`) |
| Serviços do Compose | `db` (postgres:19) e `web` (Rails) |
| Subir | `./bin/up` |
| Derrubar | `./bin/down` |
| Gates | `./bin/gates` |
| Fuso horário | `America/Sao_Paulo` |
| Idioma da interface | `pt-BR` |

Variáveis de ambiente, todas com valor padrão definido no `compose.yaml` (o produto sobe sem `.env`; na `main` esse arquivo não existe):

| Variável | Padrão | Uso |
|---|---|---|
| `PARTNER_API_KEY` | `catraca-partner-key-dev` | chave aceita no cabeçalho `X-Api-Key` |
| `GATEWAY_DELAY_SCALE` | `1.0` | multiplica o atraso do gateway simulado; os testes usam `0` |
| `DATABASE_URL` | aponta para o serviço `db`, banco `catraca_production` | conexão com o Postgres |
| `WEB_PORT` | `3000` | porta publicada no host |
| `RAILS_MAX_THREADS` | `5` | threads do Puma |
| `DB_POOL` | `20` | tamanho do pool de conexões (`bin/test` e `bin/gates` usam `40`) |
| `RAILS_LOG_LEVEL` | `info` | nível de log; os `runner` dos contratos usam `warn` |

Contas da seed:

| Papel | Nome | E-mail | Senha |
|---|---|---|---|
| Organizador A | Organizador A | `organizador.a@catraca.test` | `catraca123` |
| Organizador B | Organizador B | `organizador.b@catraca.test` | `catraca123` |
| Participante | Participante Seed | `participante@catraca.test` | `catraca123` |

## Modelo de dados

### `users`

| Coluna | Tipo | Regra |
|---|---|---|
| `name` | string | obrigatório |
| `email_address` | string | obrigatório, único, normalizado em minúsculas |
| `password_digest` | string | `has_secure_password` |
| `role` | string | `participant` (padrão) ou `organizer` |

### `events`

| Coluna | Tipo | Regra |
|---|---|---|
| `organizer_id` | FK `users` | obrigatório |
| `public_id` | string | único, formato `evt_` + 10 caracteres aleatórios; é o id usado em URLs e na API |
| `name` | string | obrigatório |
| `starts_at` | datetime | obrigatório; no futuro ao criar e ao editar |
| `venue` | string | obrigatório (local) |
| `capacity` | integer | de 1 a 100.000; `CHECK (capacity >= 1)` |
| `price_cents` | integer | maior que zero e até 100.000.000; `CHECK (price_cents > 0)` |
| `status` | string | `draft` (padrão), `published` ou `cancelled` |
| `published_at`, `cancelled_at` | datetime | preenchidos na transição |

Transições permitidas: `draft → published` e `published → cancelled`. Nenhuma outra: é validação do model `Event` em toda atualização (`update` com outra mudança de `status` devolve `false`). A criação direta em qualquer status continua permitida, para builders de teste, seed e contratos. `Event` e `Ticket` declaram `enum :status` em string, com os predicados (`published?`, `confirmed?`…) e escopos correspondentes.

### `tickets`

| Coluna | Tipo | Regra |
|---|---|---|
| `event_id` | FK `events` | obrigatório |
| `user_id` | FK `users` | nulo nas compras da API |
| `public_id` | string | único, formato `tkt_` + 10 caracteres aleatórios |
| `code` | string | único, 8 caracteres maiúsculos alfanuméricos |
| `buyer_email` | string | obrigatório |
| `channel` | string | `storefront` ou `partner` |
| `status` | string | `pending` (padrão), `confirmed`, `declined`, `cancelled`, `refunded` |
| `price_cents` | integer | cópia do preço do evento no momento da compra |
| `card_last4` | string | últimos 4 dígitos; o número completo do cartão nunca é gravado nem logado |
| `checked_in_at` | datetime | nulo até o check-in |

Rótulos de status na interface: pendente, confirmado, recusado, cancelado, estornado.

## Regras de domínio centrais

- **Vagas ocupadas** (R05): ingressos `pending` mais `confirmed` do evento. **Vagas disponíveis**: `capacity` menos ocupadas; zero em evento `cancelled`.
- **Evento à venda**: `status = published`. É o escopo `Event.on_sale`, usado pela vitrine, pela compra e pela API.
- **Concorrência** (R07): toda operação que cria ingresso ou muda `capacity` ou `status` do evento roda em transação com bloqueio pessimista da linha do evento (`SELECT ... FOR UPDATE`, via `event.with_lock`). Dentro do bloqueio, relê o estado e conta as vagas ocupadas antes de gravar. Isso serializa as compras de um mesmo evento sem travar eventos diferentes.
- **Transições de ingresso são condicionais**: cada transição é um `UPDATE ... WHERE status = <estado esperado>` (`Ticket#transition!(from:, to:, reason:)`), e quem decide se mudou é o número de linhas atualizadas, nunca uma releitura. A resposta do gateway só altera ingresso `pending`; por isso, resposta que chega depois de um cancelamento não muda nada (R11).
- **Nenhum ingresso pendente para sempre**: a tarefa recorrente `Tickets::DeclineStalePendingJob` (Solid Queue, `config/recurring.yml`, a cada minuto) recusa (`pending → declined`, com a mesma transição condicional e log) os ingressos pendentes criados há mais de `Ticket.stale_pending_after` (cinco vezes o maior atraso do gateway, 180 s na escala padrão, multiplicado por `GATEWAY_DELAY_SCALE` e nunca abaixo de 60 s). Cobre job que esgotou as tentativas ou se perdeu, e libera a vaga.
- **Dinheiro**: sempre em centavos inteiros. A interface recebe e mostra reais (`R$ 100,00`).

## Operações de domínio

Ficam em `app/services`, como objetos simples com um método de classe `call`. Controllers web e da API chamam as mesmas operações; nenhuma regra de negócio mora em controller.

| Operação | Feature | Entrada | Saída |
|---|---|---|---|
| `Tickets::Purchase.call(event_public_id:, buyer_email:, card_number:, channel:, user: nil)` | F04 | dados da compra | resultado com `ticket` ou `error` em `:invalid_request`, `:event_not_available`, `:sold_out`, verificados nessa ordem; `buyer_email` e `card_number` que não sejam `String` são `:invalid_request` |
| `PaymentGateway::Simulated.response_for(card_number)` | F04 | número do cartão | `approved` (booleano) e `delay` (segundos) |
| `GatewayResponseJob.set(wait: delay).perform_later(ticket_id, approved)` | F04 | enfileirado dentro da transação da compra; nos testes, `perform_now` | ingresso `pending` vira `confirmed` ou `declined` |
| `Ticket.decline_stale_pending!` (via `Tickets::DeclineStalePendingJob`, a cada minuto) | F04 | — | pendentes mais antigos que `Ticket.stale_pending_after` viram `declined`; devolve quantos mudaram |
| `Tickets::CheckIn.call(event:, code:)` | F06 | evento e código | um de `:invalid`, `:event_cancelled`, `:not_confirmed`, `:already_used`, `:granted` |
| `Events::Cancel.call(event)` | F07 | evento | evento `cancelled` e ingressos transicionados, na mesma transação |
| `Events::Dashboard.new(event)` | F08 | evento | os seis números de R12 |

### Gateway simulado

| Final do cartão | Resultado | Faixa do brief | Atraso sorteado |
|---|---|---|---|
| `0001` | aprovado | 2 a 5 s | 2,0 a 3,5 s |
| `0002` | recusado | 2 a 5 s | 2,0 a 3,5 s |
| `0003` | aprovado | 30 a 40 s | 30 a 36 s |
| `0004` | recusado | 30 a 40 s | 30 a 36 s |
| outro | recusado | 2 a 5 s | 2,0 a 3,5 s |

O atraso sorteado fica na metade inferior da faixa para absorver a latência de despacho do Solid Queue, cujo intervalo de polling é de 0,2 s no dispatcher e 0,1 s no worker. O atraso é multiplicado por `GATEWAY_DELAY_SCALE`.

O job é enfileirado **dentro da transação da compra**. Como a fila fica no mesmo banco, ingresso e job são gravados juntos ou nenhum dos dois: não existe ingresso `pending` sem job. O worker só enxerga o job depois do commit. `GatewayResponseJob` declara `retry_on StandardError, wait: 5.seconds, attempts: 5, jitter: 0.15`: no pior caso as tentativas terminam cerca de 23 s depois da primeira, bem antes de `Ticket.stale_pending_after` (180 s na escala padrão; a soma é conferida por teste). Um ingresso cujo job esgota as tentativas (ou se perde) fica visível em `solid_queue_failed_executions` e é recusado pela tarefa recorrente `Tickets::DeclineStalePendingJob` depois de `Ticket.stale_pending_after`, liberando a vaga.

Cada transição de ingresso e cada resposta do gateway gera uma linha de log em nível info (id público do ingresso, status anterior e novo), sem número de cartão. Resposta **aprovada** que chega para ingresso que já não está pendente é logada em nível `warn`.

### Transições de ingresso

- **Uma a uma:** `Ticket#transition!(from:, to:, reason:)`, usada pelo gateway e pela varredura de pendentes.
- **Em lote:** `Ticket.transition_all!(escopo, from:, to:, reason:)`: um único `UPDATE ... WHERE status = from` sobre o escopo (relation de `Ticket`), devolve a quantidade alterada e gera **uma** linha de log agregada (quantidade, `from -> to`, motivo). F07 usa `transition_all!(event.tickets, ...)` para `pending → cancelled` e depois `confirmed → refunded`, dentro do `with_lock` do evento.
- **Check-in (F06)** não usa `transition!`, porque o status não muda: é o `UPDATE` condicional próprio (`status = 'confirmed' AND checked_in_at IS NULL`), decidido pelo número de linhas.
- **Corrida aceita:** um ingresso `pending` de evento que está sendo cancelado pode terminar `declined` (e não `cancelled`) se a varredura de pendentes vencer a corrida de milissegundos. Os dois estados liberam a vaga e são aceitos.

## Rotas

| Rota | Quem | Feature |
|---|---|---|
| `GET /up` | qualquer | F01 |
| `GET /` | qualquer (vitrine) | F01 cria a página; F03 lista os eventos |
| `GET /registration/new`, `POST /registration` | visitante | F02 |
| `GET /session/new`, `POST /session`, `DELETE /session` | visitante / logado | F02 |
| `GET /events/:public_id` | qualquer | F03 |
| `POST /events/:event_public_id/purchases` | participante | F04 |
| `GET /tickets` | participante ("Meus ingressos") | F04 |
| `GET /organizer/events`, `GET /organizer/events/new`, `POST /organizer/events` | organizador | F03 |
| `GET /organizer/events/:public_id` (página de gestão), `PATCH /organizer/events/:public_id` | organizador dono | F03 |
| `POST /organizer/events/:event_public_id/publication` | organizador dono | F03 |
| `POST /organizer/events/:event_public_id/check_ins` | organizador dono | F06 |
| `POST /organizer/events/:event_public_id/cancellation` | organizador dono | F07 |
| `GET /api/partner/events` | parceiro | F05 |
| `POST /api/partner/events/:event_id/purchases` | parceiro | F05 |
| `GET /api/partner/tickets/:ticket_id` | parceiro | F05 |

As rotas de F05, F06 e F07 são declaradas em `config/routes.rb` já em F04 (declarar a rota não exige que o controller exista), com um teste que inspeciona a tabela de rotas (`Rails.application.routes.routes`: verbo, caminho e `controller#action`) sem carregar controller. O reconhecimento de cada rota é provado pelos testes de integração da feature que cria o controller. As features da W5 só criaram os controllers e não editaram o arquivo de rotas. Histórico (durante a wave W5, já concluída): enquanto o controller não existia, a rota respondia 404 limpo (`ActionDispatch::MissingController` mapeado para `:not_found` em `config/application.rb`); o boot com `eager_load` e os gates não dependem desses controllers. Por causa desse mapeamento, **404 inexplicado numa rota da wave = conferir o carregamento do controller com `bin/rails zeitwerk:check`** (nome de arquivo ou de classe errado também vira 404).

Nomes dos parâmetros de rota:

- Organizador: `resources :events, param: :public_id`. No próprio evento o parâmetro é `params[:public_id]`; nos recursos aninhados (`publication`, `check_ins`, `cancellation`) é `params[:event_public_id]`.
- Página pública: `resources :events, only: :show, param: :public_id`, com `purchases` aninhado (`params[:event_public_id]`).
- API de parceiros: `:event_id` e `:ticket_id`, lidos por `request.path_parameters`.

## Acesso (R13)

- Área do organizador: tudo sob `/organizer`, em controllers que herdam de `Organizer::BaseController`.
- Visitante é redirecionado para o login. Participante recebe 404. Organizador só carrega eventos por `Current.user.events.fetch_by_public_id!(params[...])`; evento de outro organizador resulta em 404, sem nenhum dado do evento.
- **Carga de evento por id público:** `fetch_by_public_id!` (F03) é o único caminho, sempre sobre uma relation (`Current.user.events`, `Event.on_sale`). Aceita qualquer objeto: id que não seja `String` no formato `evt_` + 10 caracteres levanta `ActiveRecord::RecordNotFound` sem consultar o banco (um `%00` na URL não vira 500). Nos controllers web o `RecordNotFound` vira 404; em `Tickets::Purchase` (F04, usado também pela API de F05) vira `:event_not_available`. `find_by!(public_id:)` e `find_by(public_id:)` não são usados no código da aplicação fora dos próprios `fetch_by_public_id`.
- **Carga de ingresso por id público:** `Ticket.fetch_by_public_id(valor)` (F04) é o único caminho, também sobre relation. Devolve `nil` sem consultar o banco quando o valor não é `String` no formato `tkt_` + 10 caracteres (byte nulo, array, hash); a API de F05 traduz `nil` em `404 ticket_not_found`.
- **Retorno depois do login:** organizador logado também não vê o formulário: a página mostra **Somente participantes podem comprar ingressos** no lugar dele, e o envio direto continua barrado com o mesmo alerta. Visitante não vê o formulário de compra: a página do evento mostra **Entre ou crie uma conta para comprar** com links para `/session/new?return_to=<caminho do evento>` e `/registration/new?return_to=...`. `remember_return_path` (concern `Authentication`) guarda o retorno na sessão só se for caminho interno (começa com `/`, sem `//`, `/\`, espaço ou caractere de controle); login de participante e cadastro redirecionam para ele. Abrir login ou cadastro sem `return_to` limpa o retorno guardado; os links entre as duas telas repassam o retorno atual. Quem exige login (`request_authentication`) redireciona para `/session/new?return_to=<request.fullpath>` (caminho, nunca a URL montada a partir do cabeçalho `Host`), e a compra enviada por visitante redireciona ao login com `return_to` da página do evento.
- A API de parceiros não usa sessão nem CSRF: autentica por `X-Api-Key`, comparado em tempo constante com `PARTNER_API_KEY`.
- **Corpo JSON e fronteira da API**: o initializer `config/initializers/partner_api_json.rb` remove o parser JSON do Rails (`ActionDispatch::Request.parameter_parsers = ActionDispatch::Request.parameter_parsers.except(:json)`); nenhuma outra rota consome JSON. Assim o Rails nunca interpreta o corpo antes da autenticação. O mesmo initializer instala o middleware Rack `PartnerApiBoundary` (antes de `Rack::MethodOverride`), que só atua nos caminhos que o roteador manda para `/api/partner` (decididos sobre os bytes, inclusive com barras repetidas); as demais rotas passam intactas. Nesses caminhos ele marca corpo e query string como já interpretados (vazios) e descarta `X-HTTP-Method-Override`, para que nem o Rack nem o Rails os interpretem; troca bytes inválidos do caminho pelo caractere de substituição; e transforma resposta de erro que não seja JSON em `{"error":"<código>"}` (`404` → `not_found`, `5xx` → `internal_error`, outros `4xx` → `invalid_request`), com um `rescue` de rede de segurança. O controller base da API (`Api::Partner::BaseController`, que herda de `ActionController::API`) trata erro inesperado num `around_action` declarado antes da autenticação (não `rescue_from`, que loga a mensagem da exceção): loga só a classe e o primeiro frame, reporta a `Rails.error` sem a mensagem original e responde `500 internal_error`. A compra lê o corpo direto de `request.body`, depois de autenticar, com limite de 8 KB (pelo `Content-Length` ou lendo no máximo 8 KB + 1 byte), e nunca usa `params`. Corpo acima do limite ou malformado responde `422 invalid_request`, sem logar a mensagem da exceção nem o corpo.

## Página de gestão e pontos de extensão

A página de gestão (`organizer/events/show`) é montada por partials, para que as features da wave paralela mexam em arquivos diferentes:

| Partial | Criado vazio por | Preenchido por |
|---|---|---|
| `organizer/events/_dashboard.html.erb` | F03 | F08 |
| `organizer/events/_check_in.html.erb` | F03 | F06 |
| `organizer/events/_cancellation.html.erb` | F03 | F07 |
| `events/_purchase.html.erb` (página pública) | F03 | F04 |

Outros pontos preparados antes da W5, para as quatro branches não editarem o mesmo arquivo:

- **Propriedade de `app/models/event.rb`:** depois de F04, F05 a F08 não editam esse arquivo. O que precisarem do evento vive em `app/services` (por exemplo `Events::Cancel`, `Events::Dashboard`) ou em um concern em `app/models/concerns/`.

- `config/routes.rb`: rotas da W5 pré-declaradas em F04.
- `test/support/builders.rb` (F04), carregado pelo `test_helper`: `create_organizer`, `create_participant`, `create_event(organizer: nil, status: "published", **attrs)` e `create_ticket(event:, status: "confirmed", **attrs)`, que aceita `price_cents`, `checked_in_at`, `code`, `buyer_email`, `channel` e `user`. O login nos testes usa o `sign_in_as` do gerador de autenticação (F02). As features da W5 não editam `test/test_helper.rb` nem `test/support/builders.rb`; ajudantes próprios ficam em `test/support/<feature>_helpers.rb`. O `test_helper` carrega todo `test/support/**/*.rb`; cada arquivo se inclui com `ActiveSupport.on_load(:active_support_test_case)` (ou `:action_dispatch_integration_test`). Como o Minitest 6 não tem `stub`, `test/support/stub_helpers.rb` (F04) oferece `with_stubbed(objeto, :metodo, lambda) { ... }`.

## Nomes dos campos de formulário

| Formulário | Campos | Feature |
|---|---|---|
| Cadastro | `user[name]`, `user[email_address]`, `user[password]` | F02 |
| Login | `email_address`, `password` | F02 |
| Evento | `event[name]`, `event[starts_at]`, `event[venue]`, `event[capacity]`, `event[price]` | F03 |
| Compra na vitrine | `purchase[card_number]` | F04 |
| Check-in | `check_in[code]` | F06 |

O número do cartão nunca vai para o log: `filter_parameters` inclui `/card/i`, que cobre `card_number` e o `cardNumber` da API.

## Testes

- Testes de modelo e de operação para regras; testes de integração (`ActionDispatch::IntegrationTest`) para fluxos HTTP.
- Concorrência é testada com threads reais contra o Postgres, fora de transação de teste.
- Nos testes, `GATEWAY_DELAY_SCALE=0` e os jobs são executados com os helpers do Active Job; nenhum teste dorme esperando o gateway.
- A primeira coisa do `test/test_helper.rb`, antes de `require "rails/test_help"`, é a trava: aborta se a `DATABASE_URL` não terminar em `_test`.
- `config.active_record.maintain_test_schema = false` e `parallelize(workers: 1)`: o banco de teste é preparado só por `db:create db:migrate`, em um único processo.
- `bin/test` e `bin/gates` definem `GATEWAY_DELAY_SCALE=0` e `DB_POOL=40`, para os testes com 30 threads terem conexão.

## Convenções de harness

- **Ambiente Rails do container**: `RAILS_ENV=production`, sem SSL forçado e sem `credentials`; o `compose.yaml` traz um `SECRET_KEY_BASE` padrão, válido só para o ambiente local. Banco da aplicação: `catraca_production`.
- **Testes nunca tocam o banco da aplicação**: `bin/gates` e `bin/test [caminhos]` rodam com `RAILS_ENV=test`, `GATEWAY_DELAY_SCALE=0`, `DB_POOL=40` e `DATABASE_URL` trocada para `catraca_test`, e abortam se a URL final não terminar em `_test`. São a única forma de rodar testes, inclusive nos contratos. Adapter de jobs `:test` nos testes e `:solid_queue` na aplicação.
- **Gates sobre o código atual**: o código é copiado para a imagem, então `bin/gates` e `bin/test` rodam `docker compose build web` antes de executar. Os `docker compose exec` dos contratos pressupõem `./bin/up` feito no commit avaliado.
- **Banco construído por migrations**: aplicação e teste usam `db:create db:migrate`. `db/schema.rb` não é fonte de verdade e fica no `.gitignore` e no `.dockerignore`.
- **Entrypoint**: `bin/docker-entrypoint` só cria, migra e semeia o banco quando o comando é o servidor; `docker compose run` de qualquer outro comando não toca no banco.
- **Gerar arquivos no host** (generators): `docker compose run --rm --user "$(id -u):$(id -g)" -v "$PWD":/rails web <comando>`, com bind mount pontual do código.
- **Conexões**: Puma com 5 threads (`RAILS_MAX_THREADS`), worker do Solid Queue com 3 threads e pool do banco com 20 conexões (`DB_POOL`), para que a rajada de compras e os jobs do gateway não disputem conexão.
- **Compose**: `name: catraca` (sobrescrevível por `COMPOSE_PROJECT_NAME`), porta `${WEB_PORT:-3000}:3000`, sem `container_name`. Containers do projeto são conferidos por `docker ps -q --filter label=com.docker.compose.project=catraca`. O volume é declarado como `pgdata`, sem `name:`, e montado em `/var/lib/postgresql` (caminho das imagens `postgres` 18 em diante); o Compose o prefixa com o projeto (`catraca_pgdata` na `main`), então cada worktree tem o seu.
- **Worktrees da wave paralela**: cada worktree tem um `.env` local, ignorado pelo git e pelo build, com `COMPOSE_PROJECT_NAME=catraca-f0x` e `WEB_PORT=300x`. O Docker Compose lê esse arquivo em todo comando, então `bin/up`, `bin/down`, `bin/test`, `bin/gates`, `bin/burst` e `docker compose exec` apontam sempre para o ambiente do próprio worktree. A `main` não tem `.env`. Cookies não distinguem portas: quem avalia dois worktrees pelo navegador ao mesmo tempo usa uma janela anônima por worktree; os contratos por `curl` usam um arquivo de cookies por perfil e não são afetados.
- **Sessão e cache em HTTP local**: `config.cache_store = :memory_store`; o cookie de sessão não exige `secure`; `tmp` e `log` são graváveis pelo usuário do container.
- **Contratos**: usam `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}` e `API=${API:-$WEB}`, para valerem também nos worktrees da wave paralela.
- **`bin/down` mantém o volume** do Postgres; `./bin/down --volumes` apaga os dados. A seed roda em toda subida e é idempotente.
- **`script/web.sh`** (F02): funções de shell `web_login`, `web_get`, `web_status` e `web_post`, que cuidam de cookie e CSRF. Os contratos usam essas funções para exercitar a interface por linha de comando.
- **`bin/rails runner` em contratos**: `RUN="docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner"`; o nível `warn` mantém a saída só com o que o script imprime (`production.rb` respeita `RAILS_LOG_LEVEL`). `$RUN '<código>'` monta estado de apoio (por exemplo, um evento publicado) quando a feature que o criaria pela interface não é o objeto da avaliação.
- **`bin/burst [rodadas]`** (F05, consolidado em F09; padrão 5): rajada de 30 compras simultâneas em um evento novo de lotação 5 por rodada. Só roda contra o ambiente local do checkout (onde cria os eventos por `docker compose exec web`) e, ao sair, cancela com `Events::Cancel` os eventos que criou.

## Relatórios de avaliação

- **Quem escreve**: um agente de contexto separado do implementador (subagente novo ou outra sessão), que exercita o contrato da feature com o produto no ar.
- **Caminho**: `docs/specs/<pasta da feature>/relatorios/AAAA-MM-DD-HHMM-<sha curto>.md`.
- **Cabeçalho**: data e hora, commit avaliado, branch, ferramenta, modelo e veredito geral (aprovado ou reprovado).
- **Corpo**: tabela com uma linha por item do contrato: item, veredito (aprovado ou reprovado) e evidência (comando e saída, resposta HTTP ou trecho da página).
- **Imutável**: relatório commitado nunca é alterado. Item reprovado volta para correção e a nova rodada gera um arquivo novo.
- **Estado**: `docs/state.json` aponta para o relatório mais recente de cada feature e é atualizado em commit separado do relatório.

## Interfaces fixadas entre features

- `User has_many :events` (FK `organizer_id`). Um evento de apoio pode ser criado já publicado pelo modelo: `user.events.create!(..., status: "published", published_at: Time.current)`.
- O layout exibe apenas os flashes `notice` e `alert`; outras chaves de flash são dados de formulário (por exemplo, o e-mail digitado no login falho) e não aparecem como mensagem.
- `GET /organizer` existe desde F02 (página mínima protegida) e passa a redirecionar para `/organizer/events` em F03.
- A página pública `GET /events/:public_id` carrega por `Event.on_sale.fetch_by_public_id!`: rascunho e cancelado respondem 404. A listagem da vitrine (`GET /`) mostra `Event.on_sale.upcoming` (publicados que ainda não começaram); `Event.on_sale` continua sendo só "publicado", pois página pública, compra e API dependem dele.
- `Event.fetch_by_public_id!(public_id)`: único caminho de carga de evento por id público (ver Acesso).
- O bloqueio de edição de evento cancelado é validação do model `Event` (F03): `event.update(...)` devolve `false` quando `status` é `cancelled`. A única escrita permitida em evento publicado que o cancela é a de `Events::Cancel`. Só `draft → published` e `published → cancelled` passam na validação de transição.
- `Tickets::Purchase.call` devolve um resultado com `ticket`, `error` e `success?`.
- `Events::Cancel.call(event)` devolve um resultado com `success?` e `error` (`:already_cancelled` para evento já cancelado, `:not_cancellable` para rascunho). O evento precisa estar persistido. Dentro de `event.with_lock` (que relê o evento): se já estiver `cancelled?`, devolve `:already_cancelled`; se não for `published?`, devolve `:not_cancellable`; nos dois casos sem gravar nada; senão grava `status = "cancelled"` e `cancelled_at` numa **única** gravação (`event.update!(status: "cancelled", cancelled_at: Time.current)`), no contexto padrão e nunca em `:edit`, porque cancelar evento que já começou tem de funcionar (a regra de data no futuro só vale em `create` e `:edit`). Depois dessa gravação o evento fica bloqueado para qualquer outra. Em seguida, ainda no bloqueio, transiciona primeiro `pending → cancelled` e depois `confirmed → refunded`.
- `Events::Dashboard` expõe `confirmed`, `pending`, `check_ins`, `seats_available`, `revenue_cents` e `refunded`. No partial, cada número fica em um elemento com `data-dashboard` igual a uma das chaves literais `confirmed`, `pending`, `check_ins`, `seats_available`, `revenue` e `refunded`. A Receita é formatada pelo helper `format_brl` (F03), que recebe centavos inteiros (`nil` conta como zero) e devolve `R$ 1.234,56`.
- R05 tem uma definição só, em F04: `Event#seats_occupied`, `Event#seats_available` e o escopo `Event.with_seat_counts`, que traz a contagem agrupada para listagens (vitrine e API). A relation de `with_seat_counts` tem `SELECT` próprio e não compõe com `.count` nem `.pluck`: carregue (`.to_a`, `.each`) e use `.size`/`.length`. `seats_available` usa a lotação salva (`capacity_in_database`) em evento persistido.
- O texto **Evento cancelado** aparece só como resultado do check-in, dentro do elemento `#check-in-result`. O aviso fixo e o flash do cancelamento usam **Este evento foi cancelado**. Testes e contratos conferem a mensagem de check-in dentro de `#check-in-result`.
- O `code` do ingresso é gerado em alfabeto sem caracteres ambíguos, mas o model só valida formato de 8 caracteres maiúsculos alfanuméricos.
- `docs/state.json`: objeto `features` indexado pelo ID (`F01` a `F09`), cada um com `name`, `status` (`pending`, `in_progress`, `done`) e `report` (caminho do relatório mais recente ou `null`).
