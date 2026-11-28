# Pontos em aberto

Dúvidas, desvios da spec e decisões tomadas durante a implementação, uma seção por feature (F01 a F09). Este arquivo é revisto com o dono do projeto ao final da entrega. Medições e evidências ficam nos relatórios de avaliação de cada feature.

## Resumo para revisão humana

As decisões abaixo foram tomadas pelos agentes sem consulta e são as que mais merecem uma conferência:

> **Revisão de 28/11/2026:** o dono do projeto reviu as 11 decisões deste resumo, uma a uma, e manteve todas como estão. Nenhuma mudança de código decorreu da revisão.

1. **Limite de login elevado (F02):** `rate_limit` de 100 tentativas a cada 3 minutos, só para não barrar o avaliador, que faz todos os logins do mesmo IP. Fora do ambiente local deveria voltar a algo perto de 10.
2. **Organizador sempre cai na lista de eventos depois do login (F02):** quem entra a partir de um link para uma página de gestão vai para `/organizer/events`, não para a página pedida; só participante volta para a página de origem.
3. **Evento que já começou (F03, F04):** sai da listagem da vitrine, mas continua vendendo pela página pública e pela API (leitura literal de R02: à venda é estar publicado) e não pode mais ser editado (R01 exige data no futuro ao editar); o cancelamento continua permitido.
4. **Edição de evento não é parcial (F03):** no `PATCH` da página de gestão, campo ausente conta como vazio e a edição é rejeitada com 422. Pelo navegador o formulário sempre manda todos os campos; afeta só quem automatiza por `curl`.
5. **Atrasos do gateway na metade inferior das faixas (F04):** 2,0 a 3,5 s e 30 a 36 s, em vez de 2 a 5 s e 30 a 40 s, para que a latência do Solid Queue não empurre a resposta para fora da faixa do brief.
6. **Pendentes órfãos recusados depois de 180 s (F04):** política não pedida no brief; libera a vaga de um ingresso cujo job se perdeu ou esgotou as tentativas.
7. **Consulta de ingresso pela API devolve o `code` de qualquer canal (F05):** exigência do contrato fixo; quem tem o `ticketId` (10 caracteres aleatórios) tem o código de entrada. A compra da API também não é idempotente: repetir a requisição cria outro ingresso.
8. **Parser JSON removido da aplicação inteira e middleware na borda da API (F05):** toda resposta sob `/api/partner` é JSON, inclusive erros de roteamento; uma rota futura que precise de JSON lê o corpo à mão.
9. **Check-in em evento cancelado (F06, F07):** o campo continua disponível e vale a lista inteira de R10; um ingresso que já tinha check-in e foi estornado sai de Check-ins e entra em Estornados no painel.
10. **`bin/burst` grava no banco local (F05, F09):** cada rodada cria um evento do organizador A; ao final o script cancela esses eventos (saem da vitrine e da API), mas eles continuam na lista de eventos do organizador A, como cancelados, até `./bin/down --volumes`.
11. **Segredos fixos do ambiente local (F01):** `SECRET_KEY_BASE` e a chave de parceiro padrão estão no `compose.yaml`, valem só para uso local e precisam ser trocados em qualquer outro ambiente.

## F01 — Fundação e harness

- **Versões fixadas:** `ruby:3.4.13-slim`, Rails 8.1.4.1, `postgres:19`, Solid Queue 1.7.2. A 3.4.12 foi descartada porque o Brakeman a reprova (CVE corrigido na 3.4.13).
- **Removidos do app gerado:** `bin/ci`, `config/ci.rb`, `bin/dev`, `bin/setup`, `bundler-audit`, `web-console`, `capybara` e `selenium-webdriver` (pressupõem Ruby no host ou não são usados). `bin/brakeman` sem `--ensure-latest`, para os gates não falharem só porque saiu uma versão nova do Brakeman.
- **`allow_browser versions: :modern`:** o `ApplicationController` gerado bloqueia navegadores antigos (406); os controllers da API de parceiros não herdam esse filtro (herdam de `ActionController::API`).
- **Gates e ambiente no ar:** `bin/gates` e `bin/test` reconstroem a imagem `catraca-web`, a mesma usada pelo `web`. O container no ar segue com a imagem antiga até o próximo `./bin/up`.
- **`compose.yaml`:** `DATABASE_URL` e `SECRET_KEY_BASE` do `web` são fixos, sem interpolar o shell do host, para que uma `DATABASE_URL` exportada por outro projeto não redirecione o app nem os testes. Os demais valores seguem `${VAR:-padrão}`.

## F02 — Contas e acesso

- **Sem redefinição de senha:** removida do gerador de autenticação (controller, mailer, views e rota); fora do brief.
- **Falha de login:** redireciona para `/session/new` com o flash **E-mail ou senha inválidos** (comportamento do gerador), em vez de renderizar com 422.
- **Destinos:** organizador sempre vai para `/organizer` (lista de eventos) depois do login, mesmo que tenha tentado outra página; o logout redireciona para `/` com 303.
- **Participante na área do organizador:** recebe 404 com a página `public/404.html`.
- **`rate_limit` de 100 a cada 3 minutos:** ver o resumo. O limitador usa o cache da aplicação, que nos testes é `:null_store`, então o limite não tem teste automatizado; os testes cobrem 12 logins seguidos sem bloqueio.
- **Expiração de sessão:** o registro de `Session` vale por 30 dias e o cookie expira em 30 dias, em vez de `permanent`. Não há limpeza periódica da tabela `sessions`.
- **Login:** troca a sessão Rails (`reset_session`) preservando só a página de retorno; campos ausentes, vazios, que não sejam texto ou com byte nulo contam como credencial inválida. O e-mail digitado volta preenchido via flash, truncado em 254 caracteres.

## F03 — Eventos e vitrine

- **Busca por `public_id`:** `Event.fetch_by_public_id!` (sobre `Current.user.events` ou `Event.on_sale`) é o único caminho de carga por id público. Id que não seja `String` no formato `evt_` + 10 caracteres dá `RecordNotFound` sem consultar o banco (um `%00` na URL não vira 500).
- **Vitrine só com eventos futuros:** a listagem de `GET /` mostra `Event.on_sale.upcoming`; evento publicado que já começou sai da listagem, mas a página pública e a compra seguem valendo (ver o resumo). Substitui o caso de borda original da spec ("continua na vitrine").
- **Sem paginação:** a vitrine e a lista do organizador mostram todos os eventos (fora de escopo).
- **Evento já iniciado não é editável:** leitura literal de R01; qualquer edição de evento cuja data passou dá 422, até a de outro campo.
- **Entrada do formulário:** o model lê só `name`, `starts_at`, `venue`, `capacity` e `price`. Campo ausente conta como vazio (o `PATCH` não é parcial, ver o resumo); valor que não seja texto ou com byte nulo deixa o campo inválido. Tudo isso dá 422, nunca 400 ou 500.
- **Data de início:** aceita só o formato do `datetime-local` (`AAAA-MM-DDTHH:MM`), no fuso da aplicação; data inexistente (31/02) é inválida em vez de ser ajustada.
- **Preço:** além dos formatos da spec, aceita o prefixo `R$` e espaços nas pontas; `1,234.56` (padrão americano) é rejeitado. Nome e local têm no máximo 255 caracteres.
- **Falha de publicação:** redireciona para a página de gestão com o erro no flash `alert`.
- **Página de gestão com erro:** o resumo mostra os valores gravados; o formulário mantém o que foi digitado. A página também mostra o id público do evento ("ID do evento", acrescentado em F09).
- **`GET /organizer`:** só redireciona para `/organizer/events`.

## F04 — Compra, vagas e gateway

- **Resposta da compra na vitrine:** cartão inválido e esgotado redirecionam para a página do evento com o flash `alert` (**Número de cartão inválido** / **Ingressos esgotados**), em vez de renderizar a página com 422. Qualquer valor de cartão que não seja texto é cartão inválido, nunca 400 ou 500.
- **Entradas da operação:** além da spec, `Tickets::Purchase` trata como `:invalid_request` e-mail com mais de 254 caracteres, texto com codificação inválida e `user` que não seja `User`.
- **"Meus ingressos":** lista `Current.user.tickets`; compras da API não têm `user` e não aparecem.
- **Visitante e organizador na página do evento:** visitante vê **Entre ou crie uma conta para comprar**, com links que guardam o retorno (só caminho interno); organizador vê **Somente participantes podem comprar ingressos** no lugar do formulário, e o envio direto dá o mesmo alerta.
- **Ingresso pendente órfão:** a tarefa recorrente `Tickets::DeclineStalePendingJob` (a cada minuto) recusa pendentes criados há mais de `Ticket.stale_pending_after` (180 s no modo padrão), liberando a vaga (ver o resumo).
- **Escala do atraso do gateway:** `GATEWAY_DELAY_SCALE` só aceita valor finito de 0 a 100; texto, negativo, `Infinity`, `NaN` ou `1e999` caem em 1,0 (modo do avaliador). Endurecido em F09.
- **Compra de evento já iniciado:** continua valendo pela página pública e pela API (ver o resumo).
- **Sem limite por participante:** não há limite de ingressos por participante nem proteção contra duplo clique; cada envio é uma compra (fora do brief).
- **Rota pré-declarada sem controller:** responde 404 (`ActionDispatch::MissingController` mapeado para `:not_found`), em vez de 500.

## F05 — API de parceiros

- **Fronteira da API (`PartnerApiBoundary`):** middleware Rack que só age nos caminhos de `/api/partner` (inclusive com barras repetidas). Nesses caminhos, corpo e query string não são interpretados pelo Rack nem pelo Rails e `X-HTTP-Method-Override`/`_method` não mudam o verbo; caminho com UTF-8 inválido segue a ordem normal (`401`, depois `404`/`422`) em vez de `400`; resposta de erro que não seja JSON vira `{"error":"<código>"}` (`404` → `not_found`, `5xx` → `internal_error`, outros `4xx` → `invalid_request`). Detalhes na arquitetura.
- **Erro inesperado:** tratado por um `around_action` do controller base, não `rescue_from` (que loga a mensagem da exceção). Loga só a classe e o primeiro frame, reporta a `Rails.error` sem a mensagem original e responde `500 {"error":"internal_error"}`.
- **Limite do corpo da compra:** acima de 8 KB (pelo `Content-Length` ou lendo no máximo 8 KB + 1 byte) a compra responde `422 invalid_request` sem interpretar o corpo.
- **Chave:** com `PARTNER_API_KEY` ausente ou vazia, toda chamada responde `401` (em vez de `500`). Cabeçalho `X-Api-Key` repetido responde `401`.
- **Sem idempotência e `code` na consulta:** ver o resumo.
- **Formato na URL e `Accept`:** ignorados; toda resposta é JSON (`/api/partner/events.xml` lista em JSON).

## F06 — Check-in

- **Evento cancelado:** das duas opções de R10, o campo de check-in continua disponível e vale a lista inteira (código inválido continua **Ingresso inválido para este evento**; qualquer ingresso do evento recebe **Evento cancelado**). Rascunho não mostra o formulário.
- **Entradas hostis:** valor que não seja texto, com mais de 100 caracteres, com byte nulo, com caractere não ASCII ou que, sem espaços nas pontas e em maiúsculas, não tenha o formato do código (8 caracteres `A-Z0-9`) resulta em **Ingresso inválido para este evento**, sem consultar o banco; nunca 400 ou 500.
- **Resultado na página:** a mensagem vem por `flash[:check_in]` (fora dos flashes do layout) e aparece só em `#check-in-result`; o envio redireciona com `303 See Other`, então recarregar a página não repete o check-in.
- **Corrida leitura/gravação:** quando o `UPDATE` condicional altera 0 linhas, a operação relê evento e ingresso e devolve **Evento cancelado**, **Ingresso não confirmado** ou **Ingresso já utilizado** conforme o que mudou (a spec foi ajustada; antes era sempre "já utilizado").

## F07 — Cancelamento de evento

- **Cópia do evento com alterações não salvas:** `Events::Cancel` recarrega o evento recebido antes do `with_lock` (que recusa registro sujo); alterações não salvas da cópia do chamador são descartadas, nunca gravadas.
- **Resultado:** `error` é `nil` no sucesso, `:already_cancelled` para evento já cancelado e `:not_cancellable` para rascunho, para que um clique duplo não pareça erro. A spec e a arquitetura foram atualizadas.
- **Textos:** sucesso com o flash **Este evento foi cancelado.**; evento já cancelado com o aviso neutro **Este evento já foi cancelado.**; rascunho com **Só é possível cancelar um evento publicado.** A página de gestão do evento cancelado mostra o aviso fixo **Este evento foi cancelado em DD/MM/AAAA às HH:MM.**; o texto "Evento cancelado" fica reservado ao resultado do check-in.
- **Botão:** **Cancelar evento** só em evento publicado, com confirmação do navegador (`data-turbo-confirm`).
- **`POST` direto sem token:** responde 422 (proteção CSRF do Rails, antes da autenticação), sem alterar nada.

## F08 — Painel do evento

- **Uma única consulta, inclusive para as vagas:** `Events::Dashboard` relê o evento com uma única agregação sobre os ingressos, que também devolve as vagas ocupadas; os seis números saem do mesmo instante do banco e não se contradizem se uma compra entrar no meio. As vagas continuam vindo de `Event#seats_available` (R05 não é duplicada).
- **Valores gravados depois de edição inválida:** a página re-renderizada com 422 mostra Vagas disponíveis pela lotação e pelo status gravados, nunca pelo valor digitado.
- **Evento cancelado com check-in feito:** o ingresso estornado sai de Check-ins e entra em Estornados (ver o resumo).

## F09 — Integração e fluxo do avaliador

- **Teste do fluxo:** `test/integration/evaluator_flow_test.rb` tem quatro testes: passos 2 a 11 (um teste só, com um método por bloco 2–4, 5–8 e 9–11, porque os três compartilham E1), 12 a 14, 15 e 16. O `setup` carrega a seed real, equivalente ao passo 1, para usar as contas do README; todo o resto é HTTP. A única chamada direta é executar o `GatewayResponseJob` de um ingresso específico, que faz o papel do atraso do gateway. O passo 15 é sequencial no teste; a simultaneidade real é provada por `bin/burst` e pelos testes com threads.
- **`bin/burst`:** padrão de 5 rodadas. Recusa (código 1) `API`/`WEB` que não seja o ambiente local deste checkout, porque os eventos são criados por `docker compose exec web`. Sem `PARTNER_API_KEY` no shell, lê a chave do container `web` em execução. Espera as confirmações em laço (até 60 s). Cada execução marca os seus eventos com um nome único e, ao sair (sucesso, falha ou interrupção), cancela todos os eventos com esse marcador; se algum não terminar cancelado, avisa com os ids e sai com código 1. Efeito no banco: ver o resumo.
- **Página de gestão mostra o id público** ("ID do evento", em `<code>`), para quem percorre o fluxo pegar `$E1`, `$E3`, `$E4` sem depender da URL.
- **Endurecimentos da borda da API:** a decisão de caminho e a troca de bytes inválidos operam sobre os bytes (um `PATH_INFO` em UTF-8 com byte inválido dava 500 em vez de 401; só aparecia em teste, porque o Puma entrega o caminho em binário); `Rails.error` recebe `PartnerApiBoundary::UnexpectedError` com o nome da classe original e o backtrace, nunca a mensagem.
- **Defeitos de integração:** nem o teste automatizado do fluxo nem a execução real em clone limpo encontraram defeito de integração entre F05, F06, F07 e F08.
- **PRs da wave e datas dos commits:** a lista de commits de cada PR inclui os merges da `main` na branch feitos antes da integração; o primeiro commit de cada PR continua anterior ao último commit de todos os outros.
