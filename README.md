# Lab 001 — Ring Buffer no Metal vs. Runtime (C → Go)

Laboratório prático focado em desmontar o vazamento silencioso de `slice = slice[1:]` em Go e construir uma fila FIFO $O(1)$ contígua em memória (*cache-friendly*) em **C** e **Go**.

## Objetivos
1. Observar como um **Ring Buffer (Buffer Circular)** opera em memória contígua com zero alocações no *hot path* (`head`, `tail`, `count`, `cap`).
2. Comparar o código de máquina gerado em C para aritmética modular genérica (`% cap`) versus máscara de bits em potências de 2 (`& (cap - 1)`).
3. Medir empiricamente em Go a diferença de alocações (`B/op`, `allocs/op`), retenção de heap e latência (`ns/op`) entre uma fila ingênua com slice (`s = s[1:]`) e um Ring Buffer de capacidade fixa.
4. Inspecionar decisões de **Escape Analysis** do compilador Go (`go build -gcflags="-m"`).

## Contexto Técnico
- **Memória e CPU:** layout contíguo, *cache lines* de 64 bytes e custo de divisão inteira (`div`) versus máscara bit a bit (`and`).
- **Runtime Go:** *escape analysis* (`stack` vs. `heap`), retenção de *backing arrays* em slices e pressão sobre o Garbage Collector.
- **Aplicação prática:** sistemas backend de baixa latência (rate limiters, buffers de telemetria, ingestão de dados e *backpressure* em pipelines de eventos).

## Estrutura do Laboratório
```text
.
├── .gitignore
├── Dockerfile
├── docker-compose.yml
├── Makefile
├── README.md
├── c/
│   └── ring_buffer.c
└── go/
    ├── go.mod
    ├── ringbuffer.go
    └── ringbuffer_test.go
```

## Pré-requisitos e Execução

### Via Podman (Recomendado)
```bash
make container-build
make container-up
make container-exec TARGET=all
```

Ou em container efêmero (`--rm`):
```bash
make container-run
```

Liste todos os alvos disponíveis com `make help`.

### Localmente (Linux/macOS)
Requisitos: `gcc`, `make`, `objdump` (`binutils`) e `go >= 1.22`.

```bash
make all
```

## Roteiro de Verificação Empírica

### 1. C no metal: memória contígua, wrap-around e benchmark
```bash
make run-c
```
**O que observar:**
- Os endereços de `&rb.buf[0]`, `&rb.buf[1]`, `&rb.buf[2]` diferem exatamente por `8` bytes (`sizeof(int64_t)`): todos residem lado a lado na mesma *cache line* L1 (64 bytes comportam 8 elementos `int64_t`).
- O tempo total para 10.000.000 de operações push+pop sem nenhuma chamada a `malloc`/`free`.

### 2. C no assembly: `% cap` vs. `& (cap - 1)`
```bash
make asm-c
```
**O que observar:**
- Compare as instruções geradas em `rb_push_mod` vs. `rb_push_mask`.
- Em `rb_push_mod` (quando `cap` é dinâmico em runtime), a CPU executa uma divisão inteira (`div`/`udiv`).
- Em `rb_push_mask` (quando `cap` é potência de 2), o compilador emite apenas um `and` bit a bit.

### 3. Go: `SliceQueue` (`s = s[1:]`) vs. `RingBuffer`
```bash
make test-go
make bench-go
```
**O que observar:**
- Em `BenchmarkSliceQueue_PushPop`: observe `B/op` e `allocs/op`. Mesmo mantendo poucos elementos ativos na fila, `s = s[1:]` avança o ponteiro inicial do slice sem reciclar o espaço anterior — forçando realocações sucessivas do *backing array* no heap.
- Em `BenchmarkRingBuffer_PushPop`: espere **`0 B/op`** e **`0 allocs/op`** no *hot path*.
- Em `TestSliceQueueRetention`: observe como `cap(q.data)` cresce enquanto `len(q.data)` permanece pequeno (vazamento lógico de capacidade/referências).

### 4. Go: Escape Analysis (Stack vs. Heap)
```bash
make escape-go
```
**O que observar:**
- Quais structs/slices permanecem na **stack** (`does not escape`) e quais escapam para o **heap** (`escapes to heap`, `moved to heap`).

## Critérios de Validação
- `make run-c` compila sem warnings (`-Wall -Wextra -Werror`) e executa 10M de ciclos com wrap-around validado.
- `make asm-c` evidencia a diferença de instrução entre módulo dinâmico e máscara de bits.
- `make test-go` passa em 100% dos testes unitários (ordem FIFO, wrap-around, fila cheia e fila vazia).
- `make bench-go` comprova `0 allocs/op` no `RingBuffer` contra alocações crescentes na `SliceQueue`.
