# Runs on every server boot (bin/docker-entrypoint), so everything here must be
# idempotent: use find_or_create_by! / find_or_initialize_by and never plain create!.
# Features append their seed data above the final log line.

puts "[seed] Seed concluída."
