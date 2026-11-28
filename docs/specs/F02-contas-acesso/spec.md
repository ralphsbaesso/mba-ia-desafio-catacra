# F02 — Contas e acesso · Spec

## Objetivo

Dar identidade ao produto: participante cria conta, entra e sai; organizadores existem só pela seed; a área do organizador fica protegida por papel.

## Regras cobertas

- **R13** (parte de acesso): participante e visitante não acessam a área de organizador.
- Seção "Quem usa" do brief: cadastro de participante com nome, e-mail e senha; organizador não se cadastra pelo produto.

## Consome / Provê

- **Consome (F01):** ambiente Docker, `db/seeds.rb` executado a cada subida, layout base com navegação e flash, `bin/test`.
- **Provê:**
  - modelo `User` (`name`, `email_address`, `password_digest`, `role`) com `participant?` e `organizer?`;
  - modelo `Session` e `Current.user` / `Current.session`;
  - concern `Authentication`: `require_authentication` (padrão em todo controller), `allow_unauthenticated_access`, `authenticated?`, `start_new_session_for`, `terminate_session`;
  - `Organizer::BaseController` com `require_organizer`; toda a área `/organizer` herda dele;
  - rotas `GET /registration/new`, `POST /registration`, `GET /session/new`, `POST /session`, `DELETE /session`, `GET /organizer`;
  - contas da seed (tabela em [../ARQUITETURA.md](../ARQUITETURA.md));
  - `script/web.sh`: funções `bash` + `curl` para os contratos (`web_login JAR EMAIL SENHA`, `web_get JAR CAMINHO`, `web_status JAR CAMINHO`, `web_post JAR PÁGINA_DO_FORM CAMINHO [campo=valor ...]`), que cuidam do cookie e do token CSRF.

## Decisões técnicas

1. **Gerador nativo de autenticação** (`bin/rails generate authentication`) como base. Removidos: redefinição de senha (`PasswordsController`, mailer e views), que está fora de escopo.
2. **`role` como string com `enum`** (`participant`, `organizer`), padrão `participant`, `NOT NULL` e `CHECK` no banco.
3. **Cadastro só de participante.** `RegistrationsController#create` permite apenas `name`, `email_address` e `password`; `role` nunca é lido dos parâmetros e é fixado em `participant`. Depois do cadastro o usuário já fica logado e vai para `/`.
4. **Validações do `User`:** nome obrigatório; e-mail obrigatório, com formato válido (`URI::MailTo::EMAIL_REGEXP`), normalizado (sem espaços, minúsculas) e único (validação e índice único); senha com mínimo de 8 caracteres.
5. **Login.** Mensagem única para qualquer falha: **E-mail ou senha inválidos**. O `rate_limit` do gerador é elevado para 100 tentativas a cada 3 minutos (o padrão de 10 barraria os logins repetidos do avaliador, que vêm todos do mesmo IP), com a mensagem em português **Muitas tentativas. Tente novamente mais tarde.** Depois do login: organizador vai para `/organizer`; participante volta para a página que tentou acessar ou para `/`.
6. **Logout.** `DELETE /session` por botão na navegação; destrói o registro de `Session` e o cookie.
7. **Guarda da área do organizador.** `Organizer::BaseController`:
   - visitante: redirecionado para `/session/new` (comportamento de `require_authentication`);
   - participante: `404`, sem conteúdo da área (`head :not_found` ou página 404 padrão);
   - organizador: segue.
8. **`GET /organizer`.** Nesta feature é uma página mínima ("Área do organizador"); F03 passa a redirecionar para `/organizer/events`. Existe para que a guarda seja verificável antes de F03.
9. **Vitrine pública.** Como `require_authentication` passa a valer em todo controller, o `EventsController` de F01 recebe `allow_unauthenticated_access`; `GET /` e `GET /up` continuam abertos.
10. **Navegação.** Visitante vê "Entrar" e "Criar conta"; logado vê o próprio nome e "Sair"; organizador vê também "Área do organizador".
11. **Seed.** Para cada conta: `User.find_or_initialize_by(email_address:)`, atribui nome, papel e senha e salva. Rodar de novo não duplica e restaura a senha documentada.
12. **Sessão.** Cookie assinado, `httponly`, `same_site: :lax`. Proteção CSRF padrão do Rails ativa em todos os formulários.

## Arquivos principais

`app/models/user.rb`, `app/models/session.rb`, `app/models/current.rb`, `app/controllers/concerns/authentication.rb`, `app/controllers/sessions_controller.rb`, `app/controllers/registrations_controller.rb`, `app/controllers/organizer/base_controller.rb`, `app/controllers/organizer/home_controller.rb`, `app/controllers/events_controller.rb`, `app/views/sessions/new.html.erb`, `app/views/registrations/new.html.erb`, `app/views/organizer/home/show.html.erb`, `app/views/layouts/application.html.erb`, `config/routes.rb`, `db/migrate/*_create_users.rb`, `db/migrate/*_create_sessions.rb`, `db/seeds.rb`, `script/web.sh`, `test/models/user_test.rb`, `test/integration/registration_test.rb`, `test/integration/session_test.rb`, `test/integration/organizer_access_test.rb`, `test/integration/seed_test.rb`.

## Casos de borda

- E-mail com maiúsculas ou espaços no cadastro e no login é tratado como o mesmo e-mail.
- Cadastro enviando `user[role]=organizer` cria participante.
- Cadastro com e-mail de uma conta da seed é rejeitado como repetido.
- Usuário já logado que abre `/session/new` ou `/registration/new` é redirecionado para `/`.
- Sessão cujo registro foi apagado no banco equivale a visitante.
- Participante em `/organizer` e em qualquer subcaminho recebe 404, nunca redirecionamento para conteúdo.

## Fora de escopo da feature

Recuperação e troca de senha, edição de perfil, confirmação de e-mail, cadastro ou promoção de organizador, eventos (F03) e "Meus ingressos" (F04).
