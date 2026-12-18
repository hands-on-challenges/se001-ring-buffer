CC             := gcc
CFLAGS         := -std=c11 -O2 -Wall -Wextra -Werror
CONTAINER_CMD  ?= podman
IMAGE_NAME     ?= lab001-ringbuffer
CONTAINER_NAME ?= lab001-ringbuffer-dev
CONTAINERFILE  := $(if $(wildcard Containerfile),Containerfile,Dockerfile)
VOLUME_FLAG    ?= :Z
TARGET         ?= all

.PHONY: help all \
	build-c run-c asm-c \
	build-go test-go bench-go escape-go clean \
	container-build container-up container-shell container-run container-exec \
	container-status container-logs container-stop container-rm container-destroy

help:
	@echo "Lab 001 — Ring Buffer (C -> Go) | Comandos disponíveis:"
	@echo ""
	@echo "  [Container — Podman]"
	@echo "  make container-build    Constroi a imagem ($(IMAGE_NAME))"
	@echo "  make container-up       Sobe container persistente em background ($(CONTAINER_NAME))"
	@echo "  make container-shell    Abre bash interativo no container em execucao"
	@echo "  make container-run      Roda 'make all' em container efemero (--rm)"
	@echo "  make container-exec     Roda um alvo no container ativo (ex.: make container-exec TARGET=bench-go)"
	@echo "  make container-status   Mostra status do container e da imagem"
	@echo "  make container-logs     Exibe logs do container"
	@echo "  make container-stop     Para o container"
	@echo "  make container-rm       Para e remove o container"
	@echo "  make container-destroy  Remove container + imagem + artefatos locais (reset total)"
	@echo ""
	@echo "  [Build, Testes e Instrumentacao — C e Go]"
	@echo "  make all                Executa toda a bateria (C + asm + Go build/test/bench/escape)"
	@echo "  make build-c            Compila c/ring_buffer.c -> build/ring_buffer"
	@echo "  make run-c              Compila e executa o experimento em C"
	@echo "  make asm-c              Inspeciona assembly x86-64 (rb_push_mod vs rb_push_mask)"
	@echo "  make build-go           Compila o modulo Go (go build ./...)"
	@echo "  make test-go            Roda testes unitarios e evidencia de retencao em Go"
	@echo "  make bench-go           Roda benchmarks Go com -benchmem"
	@echo "  make escape-go          Roda escape analysis do compilador Go (-gcflags='-m')"
	@echo "  make clean              Remove pasta build/"

all: run-c asm-c build-go test-go bench-go escape-go

# ==============================================================================
# C & Go (execução local ou dentro do container)
# ==============================================================================

build-c:
	@mkdir -p build
	$(CC) $(CFLAGS) c/ring_buffer.c -o build/ring_buffer

run-c: build-c
	@echo "=== [1/6] Executando Ring Buffer em C ==="
	./build/ring_buffer

asm-c: build-c
	@echo ""
	@echo "=== [2/6] Assembly: rb_push_mod (% cap) vs rb_push_mask (& (cap-1)) ==="
	@objdump -d --disassemble=rb_push_mod build/ring_buffer || objdump -d build/ring_buffer | grep -A 25 "<rb_push_mod>:"
	@echo ""
	@objdump -d --disassemble=rb_push_mask build/ring_buffer || objdump -d build/ring_buffer | grep -A 25 "<rb_push_mask>:"

build-go:
	@echo ""
	@echo "=== [3/6] Compilando modulo Go ==="
	cd go && go build -v ./...

test-go:
	@echo ""
	@echo "=== [4/6] Testes Unitarios e Evidencia de Retencao em Go ==="
	cd go && go test -v ./...

bench-go:
	@echo ""
	@echo "=== [5/6] Benchmarks Go: SliceQueue (s=s[1:]) vs RingBuffer ==="
	cd go && go test -run=^$$ -bench=. -benchmem -count=3 ./...

escape-go:
	@echo ""
	@echo "=== [6/6] Escape Analysis em Go (stack vs heap) ==="
	cd go && go build -gcflags="-m" ./...

clean:
	rm -rf build

# ==============================================================================
# Ciclo de vida do Container (Podman)
# ==============================================================================

container-build:
	$(CONTAINER_CMD) build -t $(IMAGE_NAME) -f $(CONTAINERFILE) .

container-up:
	@if $(CONTAINER_CMD) ps -a --format '{{.Names}}' | grep -qx "$(CONTAINER_NAME)"; then \
		$(CONTAINER_CMD) start $(CONTAINER_NAME); \
	else \
		$(CONTAINER_CMD) run -d --name $(CONTAINER_NAME) \
			-v "$(CURDIR):/lab$(VOLUME_FLAG)" \
			-w /lab \
			$(IMAGE_NAME) sleep infinity; \
	fi
	@$(MAKE) --no-print-directory container-status

container-shell:
	$(CONTAINER_CMD) exec -it $(CONTAINER_NAME) bash

container-run:
	$(CONTAINER_CMD) run --rm \
		-v "$(CURDIR):/lab$(VOLUME_FLAG)" \
		-w /lab \
		$(IMAGE_NAME) make all

container-exec:
	$(CONTAINER_CMD) exec -it $(CONTAINER_NAME) make $(TARGET)

container-status:
	@echo "=== Container ==="
	@$(CONTAINER_CMD) ps -a --filter "name=^/$(CONTAINER_NAME)$$"
	@echo ""
	@echo "=== Imagem ==="
	@$(CONTAINER_CMD) images --filter "reference=$(IMAGE_NAME)"

container-logs:
	$(CONTAINER_CMD) logs $(CONTAINER_NAME)

container-stop:
	-$(CONTAINER_CMD) stop $(CONTAINER_NAME)

container-rm:
	-$(CONTAINER_CMD) rm -f $(CONTAINER_NAME)

container-destroy: container-rm clean
	-$(CONTAINER_CMD) rmi -f $(IMAGE_NAME)
