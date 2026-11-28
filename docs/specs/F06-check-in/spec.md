# F06 — Check-in: spec

## Objetivo

Permitir que o organizador, na página de gestão do próprio evento, informe o código de um ingresso e receba a mensagem exata de R10, registrando a entrada uma única vez.

## Regras cobertas

R10 e R13 (só o dono faz check-in).

## Consome

- F03: página de gestão `organizer/events/show`, partial vazio `organizer/events/_check_in.html.erb`, `Organizer::BaseController`, `Event#cancelled?`, `Event#draft?`.
- F04: `Ticket` (`code`, `status`, `checked_in_at`), `Event has_many :tickets`; rota `check_ins` já declarada em `config/routes.rb`; construtores de `test/support/builders.rb`.

## Provê

- `Tickets::CheckIn.call(event:, code:)` → um de `:invalid`, `:event_cancelled`, `:not_confirmed`, `:already_used`, `:granted`.
- `Tickets::CheckIn::MESSAGES`, com o texto de cada resultado.
- Controller da rota `POST /organizer/events/:event_public_id/check_ins` (o evento é carregado por `params[:event_public_id]`).
- Formulário de check-in na página de gestão.

## Decisões técnicas

### Ordem de avaliação

A primeira situação verdadeira define o resultado:

| # | Situação | Resultado | Mensagem |
|---|---|---|---|
| 1 | código não existe ou é de outro evento | `:invalid` | Ingresso inválido para este evento |
| 2 | evento cancelado | `:event_cancelled` | Evento cancelado |
| 3 | ingresso não está `confirmed` | `:not_confirmed` | Ingresso não confirmado |
| 4 | ingresso já passou pelo check-in | `:already_used` | Ingresso já utilizado |
| 5 | nenhuma das anteriores | `:granted` | Entrada liberada |

As mensagens são constantes no código, com o texto exato do brief, sem ponto final.

### Operação

```ruby
ticket = event.tickets.find_by(code: normalize(code))   # busca restrita ao evento
return :invalid unless ticket
return :event_cancelled if event.reload.cancelled?
return :not_confirmed unless ticket.confirmed?
updated = Ticket.where(id: ticket.id, status: "confirmed", checked_in_at: nil)
                .update_all(checked_in_at: Time.current, updated_at: Time.current)
updated == 1 ? :granted : :already_used
```

- A busca parte de `event.tickets`: código de outro evento é indistinguível de código inexistente, e nenhum dado do outro evento vaza.
- `normalize` remove espaços nas pontas e converte para maiúsculas; código vazio resulta em `:invalid`.

### Check-in atômico

A gravação é um único `UPDATE ... WHERE status = 'confirmed' AND checked_in_at IS NULL`. O banco decide o vencedor: de dois check-ins simultâneos do mesmo código, um afeta 1 linha (`:granted`) e o outro 0 linhas (`:already_used`). Não há leitura seguida de escrita nem bloqueio explícito. A mesma condição impede liberar um ingresso que tenha deixado de ser `confirmed` entre a leitura e a gravação (por exemplo, estornado por um cancelamento concorrente); quando o `UPDATE` altera 0 linhas, a operação relê evento e ingresso e devolve, na ordem de R10, `:event_cancelled` (evento cancelado no meio), `:not_confirmed` (ingresso deixou de ser `confirmed`) ou `:already_used` (check-in concorrente gravou antes).

Check-in não é status: `status` continua `confirmed` e só `checked_in_at` muda. Por isso o check-in não usa `Ticket#transition!` (F04): é este `UPDATE` condicional próprio, decidido pelo número de linhas. Rota que responde 404 sem explicação: conferir o carregamento do controller com `bin/rails zeitwerk:check` (ver ARQUITETURA).

### Web

- `Organizer::CheckInsController#create` herda de `Organizer::BaseController` e carrega o evento por `Current.user.events.fetch_by_public_id!(params[:event_public_id])` (único caminho de carga por id público): evento de outro organizador responde 404; participante recebe 404; visitante vai ao login.
- Depois de chamar a operação, redireciona para a página de gestão com a mensagem em `flash[:check_in]` (padrão POST-redirect-GET, para que recarregar a página não repita o check-in).
- `organizer/events/_check_in.html.erb`: título "Check-in", campo de código (`check_in[code]`), botão e a última mensagem, dentro de um elemento com `id="check-in-result"`. O texto **Evento cancelado** só aparece ali, como resultado; testes e contrato conferem a mensagem dentro de `#check-in-result`, nunca no corpo inteiro da página. O partial é exibido para evento publicado e para evento cancelado; não é exibido em rascunho (rascunho não tem ingressos).
- Em evento cancelado o campo continua disponível e vale a lista de R10. Assim F06 não depende de F07.

## Arquivos principais

- `app/services/tickets/check_in.rb`
- `app/controllers/organizer/check_ins_controller.rb`
- `app/views/organizer/events/_check_in.html.erb`
- `test/services/tickets/check_in_test.rb`, `test/services/tickets/check_in_concurrency_test.rb`, `test/integration/organizer/check_ins_test.rb`

A feature não edita `config/routes.rb`, `test/test_helper.rb` nem `test/support/builders.rb`; ajudantes de teste próprios ficam em `test/support/check_in_helpers.rb`.

## Teste de concorrência

`check_in_concurrency_test.rb` usa `self.use_transactional_tests = false`, cria um ingresso confirmado e dispara 10 threads com o mesmo código, largadas juntas. Afirma exatamente 1 `:granted` e 9 `:already_used`.

## Casos de borda

- Código em minúsculas ou com espaços nas pontas: aceito após normalização.
- Ingresso `pending`, `declined`, `cancelled` ou `refunded`: `:not_confirmed` (em evento não cancelado).
- Evento cancelado com código inexistente: `:invalid` (a situação 1 vem antes da 2).
- Evento cancelado com ingresso já utilizado: `:event_cancelled`.
- Ingressos comprados pela vitrine e pela API são tratados da mesma forma.

## Fora de escopo

Desfazer check-in, leitura de QR code, check-in pela API, lista de presença, histórico de tentativas. O check-in depois de um cancelamento feito por F07 é verificado em F09.
