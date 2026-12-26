# Database migration. Pick another service with SERVICE=auth, for example.
SERVICE ?= wallet
DB_URL ?= postgres://payments:payments@localhost:5433/$(SERVICE)?sslmode=disable
MIGRATIONS_DIR := db/$(SERVICE)/migrations
MIGRATE := migrate -path $(MIGRATIONS_DIR) -database "$(DB_URL)"

.PHONY: migrate-up migrate-down migrate-version migrate-new

migrate-up:
	@$(MIGRATE) up

migrate-down:
	@$(MIGRATE) down 1

migrate-version:
	@$(MIGRATE) version

migrate-new:
	@test -n "$(name)" || (echo "usage: make migrate-new name=add_something" && exit 1)
	migrate create -ext sql -dir $(MIGRATIONS_DIR) -seq $(name)