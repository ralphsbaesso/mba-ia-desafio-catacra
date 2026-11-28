# Runs on every server boot (bin/docker-entrypoint), so everything here must be
# idempotent: use find_or_create_by! / find_or_initialize_by and never plain create!.
# Features append their seed data above the final log line.

# F02: seed accounts. Re-running restores the documented name, role and password.
seed_password = "catraca123"
[
  { name: "Organizador A", email_address: "organizador.a@catraca.test", role: "organizer" },
  { name: "Organizador B", email_address: "organizador.b@catraca.test", role: "organizer" },
  { name: "Participante Seed", email_address: "participante@catraca.test", role: "participant" }
].each do |attrs|
  user = User.find_or_initialize_by(email_address: attrs[:email_address])
  user.update!(name: attrs[:name], role: attrs[:role], password: seed_password)
end
puts "[seed] Contas: #{User.where("email_address LIKE ?", "%@catraca.test").count} usuários @catraca.test."

puts "[seed] Seed concluída."
