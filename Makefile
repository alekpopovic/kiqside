SHELL := /bin/bash
.DEFAULT_GOAL := help
.PHONY: help dev doctor init start stop restart status test backup restore benchmark observability ha verify
help:
	@echo 'Local stack    make dev | start | stop | restart | status | doctor'
	@echo 'Checks         make test | verify | benchmark | ha'
	@echo 'Operations     make init | observability | backup | restore SNAPSHOT=/absolute/path'
doctor:
	python3 scripts/preflight.py
init:
	bash scripts/init-production.sh
dev: start
start: doctor
	bash scripts/local-mfa.sh
	docker compose up -d --build --wait
stop:
	docker compose stop
restart:
	docker compose restart
	docker compose up -d --no-build --wait
status:
	docker compose ps
	python3 scripts/preflight.py
test:
	docker compose -f compose.yaml -f compose.maintenance.yaml --profile test run --rm test
verify:
	bash scripts/verify.sh
backup:
	bash scripts/daily-backup.sh
restore:
	@test -n "$$SNAPSHOT" -a -n "$$POSTGRES_PASSWORD" || { echo 'Supply SNAPSHOT and a fresh POSTGRES_PASSWORD'; exit 2; }
	@bash scripts/restore.sh "$$SNAPSHOT"
benchmark:
	bash bench/comparison/run.sh
observability: doctor
	docker compose -f compose.yaml -f compose.observability.yaml --profile observability up -d --build --wait
ha:
	bash scripts/sentinel-drill.sh
	bash bench/postgres_failover.sh
