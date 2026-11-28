# F08 — Painel do evento · Spec

Wave W5 (paralela). Decisões compartilhadas: [../ARQUITETURA.md](../ARQUITETURA.md). Critérios: [PRD](../../PRD.md), seção F08.

## Objetivo

Mostrar, na página de gestão, os seis números de R12 calculados a partir do estado atual dos ingressos do evento, somando as vendas de todos os canais.

## Regras cobertas

R12 (painel), R03 (receita com o preço vigente em cada compra), R05 (vagas disponíveis), R13 (só o dono vê).

## Consome

| De | Interface |
|---|---|
| F02 | `Organizer::BaseController`, `Current.user` |
| F03 | `Event`, página de gestão (`Organizer::EventsController#show`), o partial vazio `organizer/events/_dashboard.html.erb` e o helper `format_brl` |
| F04 | `Ticket` (`status`, `price_cents`, `checked_in_at`), `Event#seats_available`, construtores de `test/support/builders.rb` |

## Provê

`Events::Dashboard.new(event)`, objeto somente-leitura com:

| Método | Definição |
|---|---|
| `confirmed` | ingressos `confirmed`, inclusive os que já passaram pelo check-in |
| `pending` | ingressos `pending` |
| `check_ins` | ingressos `confirmed` com `checked_in_at` preenchido |
| `seats_available` | `event.seats_available` (R05; zero em evento cancelado) |
| `revenue_cents` | soma de `price_cents` dos ingressos `confirmed` |
| `refunded` | ingressos `refunded` |

E o bloco **Painel** na página de gestão, com os rótulos exatos: **Confirmados**, **Pendentes**, **Check-ins**, **Vagas disponíveis**, **Receita**, **Estornados**.

## Decisões técnicas

1. **Calculado na leitura, sem contadores gravados.** Os números saem de consulta agregada sobre `tickets` a cada carregamento da página. Não há coluna de cache para ficar inconsistente com compras, respostas do gateway, check-ins e cancelamentos feitos por outras features.
2. **Uma consulta agregada.** Contagens e soma vêm de um único `SELECT` com `COUNT(*) FILTER (WHERE ...)` e `SUM(price_cents) FILTER (WHERE status = 'confirmed')`, para os números serem coerentes entre si. `seats_available` continua vindo de `Event#seats_available`, que é a definição única de R05.
3. **Receita usa `tickets.price_cents`**, nunca `events.price_cents`: é a cópia do preço no momento da compra (F04). Ingresso estornado deixa de ser `confirmed` e por isso sai da receita.
4. **Canal não importa.** Nenhum filtro por `channel` ou `user_id`: compras da vitrine e da API entram iguais.
5. **Formatação.** Receita em reais com o helper `format_brl` de F03 (`R$ 350,00`), o mesmo formatador do preço do evento. Cada número fica em um elemento com `data-dashboard` igual a uma das chaves literais `confirmed`, `pending`, `check_ins`, `seats_available`, `revenue` e `refunded` (a chave da Receita é `revenue`; o método continua `revenue_cents`), para testes e avaliador lerem sem depender de layout.
6. **Acesso.** O painel não tem rota própria: é renderizado dentro de `Organizer::EventsController#show`, que já carrega o evento por `Current.user.events.fetch_by_public_id!`. Quem não é dono recebe 404 antes de qualquer número ser calculado.
7. **Sem tempo real.** Recarregar a página mostra o estado novo.
8. **Todos os status de evento.** O painel aparece em rascunho (tudo zero, vagas igual à lotação), publicado e cancelado.

## Arquivos principais

- `app/services/events/dashboard.rb` (novo)
- `app/views/organizer/events/_dashboard.html.erb` (preenche o partial)
- `app/controllers/organizer/events_controller.rb` (só se for preciso instanciar o painel em `show`)
- `test/services/events/dashboard_test.rb`, `test/integration/organizer/dashboard_test.rb` (novos)

A feature não edita `config/routes.rb`, `test/test_helper.rb` nem `test/support/builders.rb`; ajudantes de teste próprios ficam em `test/support/painel_helpers.rb`.

## Casos de borda

- Evento sem ingressos: zeros, Receita `R$ 0,00`, vagas igual à lotação.
- Ingresso `refunded` com `checked_in_at` preenchido não conta em Check-ins.
- Ingressos `declined` e `cancelled` não aparecem em nenhum número, e não ocupam vaga.
- Preço alterado entre compras: a Receita soma o valor de cada ingresso.
- Evento cancelado: Vagas disponíveis 0, mesmo com lotação livre.
- Ingressos de outros eventos nunca entram na conta.

## Fora de escopo

- Check-in real e cancelamento real alimentando o painel: F06 e F07; o encontro é verificado em F09 (CX-15, CX-17). Nesta feature, esses estados são montados direto no banco.
- Lista de ingressos ou de compradores, gráficos, exportação, filtros por período ou canal.
- Atualização automática da página.
