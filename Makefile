# otel-llm-eval-data — capture harness for LLM observability evals.
#
# Day-to-day:
#   make demo-fetch     # pull upstream OTel demo compose
#   make up             # start the stack
#   make health         # verify the stack is emitting expected signals
#   make capture SCENARIO=paymentFailure
#   make capture-all    # walk every scenario sequentially
#   make down           # stop the stack
#   make status         # show container status + capture counts

UPSTREAM_COMPOSE := deploy/upstream/docker-compose.yml
UPSTREAM_COMPOSE_EXTRA := $(wildcard deploy/upstream/compose.full.yaml deploy/upstream/compose.observability.yaml)
OVERRIDE         := deploy/docker-compose.override.yaml
COMPOSE          := docker compose -f $(UPSTREAM_COMPOSE) $(foreach f,$(UPSTREAM_COMPOSE_EXTRA),-f $(f)) -f $(OVERRIDE)

.PHONY: demo-fetch up down restart health status capture capture-all clean

demo-fetch:
	@scripts/demo-fetch.sh

up:
	@test -f $(UPSTREAM_COMPOSE) || { echo "Run 'make demo-fetch' first."; exit 1; }
	@mkdir -p data/eval
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

restart:
	$(COMPOSE) restart

health:
	@scripts/healthcheck.sh

status:
	@$(COMPOSE) ps --status running --format 'table {{.Service}}\t{{.Status}}'
	@echo
	@echo "Captures on disk:"
	@find captures -mindepth 2 -maxdepth 2 -type d 2>/dev/null \
	  | sort | sed 's|^captures/|  |' || echo "  (none)"

capture:
	@test -n "$(SCENARIO)" || { echo "Usage: make capture SCENARIO=<scenario-id>"; exit 1; }
	@scripts/capture.sh $(SCENARIO)

capture-all:
	@scripts/capture-all.sh

clean:
	@echo "This will delete data/eval/* and captures/*. Type 'yes' to confirm:"
	@read confirm; [ "$$confirm" = "yes" ] || exit 1
	rm -rf data/eval/* captures/*
