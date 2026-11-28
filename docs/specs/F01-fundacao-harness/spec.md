# F01 — Fundação e harness · Spec

## Objetivo

Entregar o esqueleto da aplicação Rails 8 rodando em Docker com Postgres 19 e o harness mínimo: três comandos (`bin/up`, `bin/down`, `bin/gates`), seed idempotente, `AGENTS.md` e os arquivos de estado e índice da documentação. Nenhuma regra de negócio do brief é implementada aqui.

## Regras cobertas

Nenhuma de R01 a R13. Cobre os critérios de "Ambiente e harness" do desafio (CA-F01-01 a CA-F01-06).

## Consome / Provê

- **Consome:** nada.
- **Provê:**
  - serviços `db` e `web` no `compose.yaml`; produto em `http://localhost:3000`;
  - `./bin/up`, `./bin/down`, `./bin/gates` e `./bin/test [caminhos]` (roda `rails test` no container, sempre no banco de teste);
  - `db/seeds.rb` executado a cada subida (as features acrescentam dados idempotentes);
  - layout base (`application.html.erb`) com navegação, mensagens flash e `csrf_meta_tags`;
  - página inicial `GET /` (`events#index`, ainda sem eventos), `GET /up` e `public/404.html` em português;
  - Solid Queue ativo dentro do Puma; locale `pt-BR`; fuso `America/Sao_Paulo`;
  - `AGENTS.md`, `CLAUDE.md`, `docs/state.json`, `docs/INDEX.md`.

## Decisões técnicas

Stack, portas e variáveis: ver [../ARQUITETURA.md](../ARQUITETURA.md).

1. **Geração do app via container.** O host não precisa de Ruby: `docker run --rm -u "$(id -u):$(id -g)" -v "$PWD":/app -w /app ruby:<versão> ...` instala o Rails 8 e roda `rails new . --name=catraca --database=postgresql --skip-kamal --skip-thruster --skip-docker --skip-ci --skip-solid --skip-action-mailbox --skip-action-text --skip-active-storage --skip-action-cable --skip-jbuilder --force`. A pasta `docs/` é preservada. A imagem Ruby usada é a mesma do `Dockerfile`, e o `docker run` define `HOME` e `GEM_HOME` em pasta gravável pelo usuário. Depois que o app existe, generators rodam com bind mount pontual: `docker compose run --rm --user "$(id -u):$(id -g)" -v "$PWD":/rails web <comando>`.
2. **Dockerfile próprio, de estágio único.** Base `ruby:<versão>-slim` com a versão fixada (o implementador confirma a tag existente no registro e a registra aqui e no `AGENTS.md`), `WORKDIR /rails`, com `libpq`, `build-essential` e `curl`; instala todas as gems (inclusive desenvolvimento e teste, para os gates rodarem na mesma imagem); pré-compila os assets com `SECRET_KEY_BASE_DUMMY=1`. Roda como usuário não-root.
3. **`RAILS_ENV=production` no serviço `web`.** Carregamento antecipado e sem recarga de código dão comportamento estável sob as 30 requisições simultâneas e nos prazos do gateway. Ajustes para rodar local, sem TLS: `config.force_ssl = false` e `config.assume_ssl = false`; logs em STDOUT.
4. **Sem segredos exigidos.** `config/credentials.yml.enc` e `master.key` são removidos. `SECRET_KEY_BASE` vem do `compose.yaml` com um valor padrão fixo, marcado como exclusivo do ambiente local. Todas as variáveis usam `${VAR:-padrão}`; não existe `.env` obrigatório e a `main` não tem esse arquivo. `.env` fica no `.gitignore` e no `.dockerignore`: só os worktrees da wave paralela o criam, com `COMPOSE_PROJECT_NAME` e `WEB_PORT`. O produto roda em HTTP local: `config.cache_store = :memory_store`, cookie de sessão sem `secure` obrigatório, `tmp` e `log` graváveis pelo usuário do container e `config.log_level` lido de `RAILS_LOG_LEVEL` (padrão `info`).
5. **Banco.** `db` usa `postgres:19` com o volume `pgdata`, declarado sem `name:` (o Compose o prefixa com o projeto: `catraca_pgdata` na `main`), montado em `/var/lib/postgresql` (caminho das imagens 18 em diante) e `healthcheck` com `pg_isready`. O banco é sempre construído por `db:create db:migrate`; `db/schema.rb` não é fonte de verdade e fica no `.gitignore` e no `.dockerignore`. A porta do Postgres **não** é publicada no host (a única porta do produto é a 3000). `DATABASE_URL` aponta para `catraca_production`. O `compose.yaml` declara `name: catraca` (sobrescrevível por `COMPOSE_PROJECT_NAME`), publica `${WEB_PORT:-3000}:3000` e não usa `container_name`, para que worktrees diferentes subam lado a lado.
6. **Solid Queue no mesmo banco.** Gem `solid_queue` adicionada à mão; as tabelas entram por uma migration normal (sem banco `queue` separado e sem `connects_to`). `config.active_job.queue_adapter = :solid_queue` em produção; plugin `solid_queue` no `config/puma.rb`. Em `config/queue.yml`, `polling_interval` de 0,2 s no dispatcher e 0,1 s no worker, que tem 3 threads. Puma com `RAILS_MAX_THREADS=5`; `pool` do `database.yml` lido de `DB_POOL`, padrão 20 (threads do Puma, do worker, dispatcher e folga). No ambiente de teste o adapter é `:test`.
7. **Entrypoint.** `bin/docker-entrypoint` roda `bin/rails db:create db:migrate` e `bin/rails db:seed` **só quando o comando é o servidor**; `docker compose run` de outro comando (testes, lint, runner) não toca no banco. A seed precisa ser idempotente porque roda em toda subida.
8. **`bin/up`.** `docker compose up --build -d --wait`. O `web` tem `healthcheck` em `GET /up`, com `start_period` de 60 s e 30 tentativas a cada 2 s, para a primeira subida (migrations e seed) não ser dada como falha; `--wait` só retorna com `db` e `web` saudáveis. Ao final imprime o endereço. Falha com código diferente de zero se algo não ficar saudável.
9. **`bin/down`.** `docker compose down --remove-orphans`, **mantendo o volume**. Justificativa: a subida seguinte reencontra os dados e reexecuta a seed sobre eles, o que exercita a idempotência e mantém as credenciais. `./bin/down --volumes` apaga também os dados.
10. **`bin/gates`.** Sem depender de a aplicação estar no ar, primeiro roda `docker compose build web` (o código é copiado para a imagem; sem o build os gates avaliariam código antigo) e depois, em sequência, parando no primeiro erro: `rubocop`, `brakeman --no-pager -q` e os testes. Os comandos rodam com `docker compose run --rm` no serviço `web`; os testes usam `RAILS_ENV=test`, `GATEWAY_DELAY_SCALE=0`, `DB_POOL=40` e `DATABASE_URL` trocada para o banco `catraca_test` (`bin/rails db:create db:migrate test`). O script aborta se a `DATABASE_URL` final não terminar em `_test`. No `test/test_helper.rb`, a primeira coisa do arquivo, antes de `require "rails/test_help"`, é a mesma trava sobre a `DATABASE_URL`. `config.active_record.maintain_test_schema = false` e `parallelize(workers: 1)`: nada além de `db:migrate` mexe no schema, e os testes rodam em um único processo. O banco de teste nunca é o da aplicação.
11. **`bin/test`.** Mesmo ambiente de teste do `bin/gates` (build, banco `_test` e as mesmas travas), repassando os argumentos para `bin/rails test`. É a única forma de rodar testes isolados, inclusive nos contratos.
12. **I18n.** Gem `rails-i18n`; `config.i18n.default_locale = :"pt-BR"`; `config.time_zone = "America/Sao_Paulo"`.
13. **Documentação de entrada.**
    - `AGENTS.md`: comandos, regras do projeto (docs em PT e código em EN; regra de negócio em `app/services` e modelos, nunca em controller; toda mudança com teste; quem implementa não avalia; relatório commitado não é alterado; commits sem coautor), o formato dos relatórios de avaliação (seção "Relatórios de avaliação" da ARQUITETURA), como gerar arquivos com bind mount, as regras da wave paralela (`.env` local por worktree com `COMPOSE_PROJECT_NAME` e `WEB_PORT`; todas as branches fazem o primeiro commit antes de qualquer uma fazer o último; nenhum merge antes de as quatro estarem aprovadas; integração por merge commit, sem squash e sem rebase; `docs/state.json` e `docs/INDEX.md` só na `main`, pelo orquestrador) e mapa dos artefatos.
    - `CLAUDE.md`: uma linha apontando para `AGENTS.md`.
    - `docs/state.json`: para cada feature, `name`, `status` (`pending`, `in_progress`, `done`) e `report` (caminho do relatório mais recente ou `null`).
    - `docs/INDEX.md`: índice da documentação (PRD, arquitetura, pasta de cada feature, tasks, estado).

## Arquivos principais

`Dockerfile`, `.dockerignore`, `compose.yaml`, `bin/up`, `bin/down`, `bin/gates`, `bin/test`, `bin/docker-entrypoint`, `config/database.yml`, `config/puma.rb`, `config/queue.yml`, `config/environments/production.rb`, `config/application.rb`, `config/routes.rb`, `db/migrate/*_create_solid_queue_tables.rb`, `db/seeds.rb`, `app/controllers/events_controller.rb`, `app/views/events/index.html.erb`, `app/views/layouts/application.html.erb`, `AGENTS.md`, `CLAUDE.md`, `docs/state.json`, `docs/INDEX.md`, `test/integration/home_test.rb`, `test/test_helper.rb`, `public/404.html`, `.gitignore`.

## Casos de borda

- Porta 3000 ocupada no host: `bin/up` falha com a mensagem do Docker; outra porta só com `WEB_PORT` explícito.
- `bin/test` ou `bin/gates` com `DATABASE_URL` que não termina em `_test`: aborta antes de rodar qualquer teste.
- `rails test` chamado direto com a `DATABASE_URL` da aplicação: a trava do `test_helper` aborta antes de carregar o Rails de teste, sem tocar no banco.
- Login por `curl` em HTTP: o cookie de sessão é aceito e reenviado.
- `bin/up` executado duas vezes seguidas: a segunda só confirma que está saudável.
- `bin/down` sem nada no ar: termina com código 0.
- `bin/gates` com a aplicação no ar: usa outro banco e não derruba nem altera o `web` em execução.
- Arquivos criados pelo container no host devem pertencer ao usuário do host (uso de `-u` na geração).

## Fora de escopo da feature

Usuários, eventos, ingressos e qualquer tela além da página inicial vazia; CI remoto; deploy.
