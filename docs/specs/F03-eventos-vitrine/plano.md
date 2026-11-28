# F03 — Eventos e vitrine · Plano

1. **Migration `events`** com colunas, índices, FK e `CHECK`s da spec.
   Verificar: `db:migrate` roda; inserir `capacity = 0` direto no banco falha.
2. **Modelo `Event`**: associação com o organizador, `enum` de status, geração de `public_id`, `to_param`, escopo `on_sale`, `User#events`.
   Verificar: testes de modelo para o padrão `draft`, formato e unicidade do `public_id` e o escopo.
3. **Validações de R01**: obrigatórios, lotação, preço e data futura nos contextos `create` e `:edit`.
   Verificar: testes de modelo para cada caso de borda de lotação e data.
4. **Preço em reais**: atributo virtual `price`, conversão para centavos e helper `format_brl`.
   Verificar: testes de modelo com `100`, `100,00`, `100.00`, `1.234,56`, `0`, `abc`, `10,999`; teste do helper.
5. **`publish!`**: transição dentro de `with_lock`, com `published_at`.
   Verificar: testes para rascunho, já publicado, cancelado e data no passado.
6. **Lista, criação e rotas do organizador** (`index`, `new`, `create`), com `GET /organizer` redirecionando para a lista.
   Verificar: teste de integração — criar com dados válidos leva à página de gestão; inválidos reexibem com 422 e mensagens.
7. **Página de gestão**: `show` com formulário de edição, `update` com `context: :edit`, bloqueio quando cancelado, botão Publicar e os três partials vazios.
   Verificar: testes de integração de edição válida e inválida, publicação e `PATCH` em evento cancelado (status montado no teste).
8. **Isolamento R13**: carregar sempre por `Current.user.events`.
   Verificar: teste de integração com dois organizadores — lista não mistura; `GET`, `PATCH` e publicação no evento alheio dão 404 e o corpo não contém o nome do evento.
9. **Vitrine e página pública**, com o partial vazio `events/_purchase`.
   Verificar: teste de integração — rascunho fora da vitrine e 404 na página pública; publicado aparece com nome, data, local e preço formatado.
10. **Gates e contrato**: `./bin/gates` verde; percorrer o [contrato](contrato.md) com `./bin/up`.
    Verificar: todos os itens passam.
