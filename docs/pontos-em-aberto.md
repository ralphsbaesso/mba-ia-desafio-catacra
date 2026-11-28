# Pontos em aberto

Desvios da spec e decisões tomadas durante a implementação, uma seção por feature.

## F01 — Fundação e harness

- **Versões fixadas:** `ruby:3.4.13-slim`, Rails 8.1.4.1, `postgres:19` (19.0), Solid Queue 1.7.2. A 3.4.12 foi descartada porque o Brakeman 8.1.1 a reprova (CVE-2026-132825, corrigido na 3.4.13).
- **Pool de conexões:** no Rails 8.1 a chave do `database.yml` é `max_connections` (antes `pool`). Ela lê `DB_POOL` (padrão 20). `ActiveRecord::Base.connection_pool.size` devolve 20.
- **Geração do app:** o `rails new` foi rodado em `ruby:3.4.12-slim` como root só para instalar `build-essential` e `libpq-dev` via apt, e depois como o usuário do host (`setpriv`), para os arquivos pertencerem a ele. Depois do `rails new`, gerou-se a migration do Solid Queue a partir do `db/queue_schema.rb` do instalador (que foi removido junto com `bin/jobs` e o `connects_to`).
- **Removidos do app gerado:** `bin/ci`, `config/ci.rb`, `bin/dev`, `bin/setup`, `bundler-audit`, `web-console`, `capybara` e `selenium-webdriver` (pressupõem Ruby no host ou não são usados). `bin/brakeman` perdeu o `--ensure-latest`, para os gates não falharem só porque saiu uma versão nova do Brakeman.
- **`docker compose port db 5432`:** com a porta não publicada, o Compose v2 imprime `:0` e sai com código 0 (não há porta publicada).
- **Teste da página inicial:** o ambiente de teste desliga a proteção CSRF, então `csrf_meta_tags` não gera a meta tag nos testes; o teste confere título e navegação, e a meta tag é conferida no produto no ar.
- **`allow_browser versions: :modern`:** o `ApplicationController` gerado bloqueia navegadores antigos (406). Os controllers da API de parceiros (F05) não devem herdar esse filtro: herdam de `ActionController::API` ou o pulam.
- **Gates e ambiente no ar:** `bin/gates` e `bin/test` reconstroem a imagem `catraca-web`, a mesma usada pelo `web`. O container no ar segue com a imagem antiga até o próximo `./bin/up`, que o recria com o código novo.
- **`compose.yaml`:** `DATABASE_URL` e `SECRET_KEY_BASE` do `web` são fixos, sem interpolar o shell do host, para que uma `DATABASE_URL` exportada por outro projeto não redirecione o app nem os testes. Os demais valores seguem `${VAR:-padrão}`.
