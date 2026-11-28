# F01 — Fundação e harness · Plano

1. **Gerar o app Rails 8 via container**, na raiz, com as flags da spec (decisão 1).
   Verificar: `Gemfile` com `rails ~> 8`, `docs/` intacta, arquivos com dono do usuário do host.
2. **Ajustar o Gemfile**: adicionar `solid_queue` e `rails-i18n`; manter `rubocop-rails-omakase` e `brakeman`. Atualizar o `Gemfile.lock` via container.
   Verificar: `bundle install` conclui dentro do container.
3. **Escrever `Dockerfile` e `.dockerignore`** (decisão 2).
   Verificar: `docker compose build` conclui.
4. **Escrever `compose.yaml`** com `name: catraca`, `db` (postgres:19, volume `pgdata` sem `name:` em `/var/lib/postgresql`, healthcheck) e `web` (porta `${WEB_PORT:-3000}:3000`, variáveis com padrão, healthcheck em `/up` com `start_period`, `depends_on` com `service_healthy`).
   Verificar: `docker compose config` não acusa erro nem variável sem valor.
5. **Configurar banco e ambiente**: `config/database.yml` por `DATABASE_URL` com `pool` de `DB_POOL` (20); `db/schema.rb` e `.env` no `.gitignore` e no `.dockerignore`; `production.rb` sem SSL forçado, com log em STDOUT, `RAILS_LOG_LEVEL`, `cache_store` em memória e cookie de sessão sem `secure`; remover credentials; locale e fuso em `application.rb`.
   Verificar: `docker compose run --rm web bin/rails db:create db:migrate` cria o banco.
6. **Instalar o Solid Queue no mesmo banco**: migration das tabelas, adapter em produção, plugin no Puma (5 threads), `config/queue.yml` com os intervalos de polling e worker de 3 threads.
   Verificar: com a aplicação no ar, o log do `web` mostra o supervisor do Solid Queue iniciado; `SolidQueue::Process.count > 0` via `bin/rails runner`.
7. **Criar `bin/docker-entrypoint`** (`db:create db:migrate` e `db:seed` só quando o comando é o servidor) e `db/seeds.rb` vazio e idempotente, com uma linha de log ao terminar.
   Verificar: log do `web` mostra a seed concluída a cada subida; `docker compose run --rm web true` não imprime a seed.
8. **Página inicial e layout**: rota raiz `events#index`, view com o título "Catraca" e texto de vitrine vazia; layout com navegação, flash e `csrf_meta_tags`; `public/404.html` em português; teste de integração para `GET /` e `GET /up`.
   Verificar: teste passa.
9. **Escrever `bin/up`, `bin/down`, `bin/gates` e `bin/test`**, executáveis, em `bash` com `set -euo pipefail`; `gates` e `test` fazem o build da imagem, definem `GATEWAY_DELAY_SCALE=0` e `DB_POOL=40` e recusam banco que não termine em `_test`; a mesma trava é a primeira coisa do `test_helper`, que também fixa `maintain_test_schema = false` e `parallelize(workers: 1)`.
   Verificar: sequência `./bin/up` → `curl localhost:3000/up` → `./bin/down` → `docker compose ps -q` vazio → `./bin/up` de novo.
10. **Fazer os gates passarem**: corrigir apontamentos de RuboCop e Brakeman no código gerado.
    Verificar: `./bin/gates` termina com código 0.
11. **Escrever `AGENTS.md`, `CLAUDE.md`, `docs/state.json` e `docs/INDEX.md`** (decisão 13).
    Verificar: todos os caminhos citados no mapa existem.
12. **Ensaio de clone limpo**: clonar o repositório em uma pasta temporária, sem volume anterior, e rodar `./bin/up`.
    Verificar: itens do [contrato](contrato.md) passam nesse clone.
