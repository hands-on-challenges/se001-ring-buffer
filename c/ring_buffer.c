#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

/*
 * Ring Buffer de capacidade dinâmica (cap qualquer) vs. potência de 2.
 * Sem alocação no hot path (push/pop): apenas leitura/escrita em array contíguo.
 */
typedef struct {
    int64_t *buf;
    size_t head;  /* índice do próximo elemento a ler (pop) */
    size_t tail;  /* índice da próxima posição livre (push) */
    size_t count; /* quantidade atual de elementos */
    size_t cap;   /* capacidade máxima */
} RingBuffer;

static void rb_init(RingBuffer *rb, int64_t *backing, size_t cap) {
    rb->buf = backing;
    rb->head = 0;
    rb->tail = 0;
    rb->count = 0;
    rb->cap = cap;
}

/* Versão 1: módulo genérico (% cap) — funciona para qualquer cap > 0 */
__attribute__((noinline))
bool rb_push_mod(RingBuffer *rb, int64_t val) {
    if (rb->count == rb->cap) {
        return false; /* buffer cheio */
    }
    rb->buf[rb->tail] = val;
    rb->tail = (rb->tail + 1) % rb->cap;
    rb->count++;
    return true;
}

/* Versão 2: máscara de bits (& (cap - 1)) — exige cap potência de 2 */
__attribute__((noinline))
bool rb_push_mask(RingBuffer *rb, int64_t val) {
    if (rb->count == rb->cap) {
        return false; /* buffer cheio */
    }
    rb->buf[rb->tail] = val;
    rb->tail = (rb->tail + 1) & (rb->cap - 1);
    rb->count++;
    return true;
}

__attribute__((noinline))
bool rb_pop_mod(RingBuffer *rb, int64_t *out) {
    if (rb->count == 0) {
        return false; /* buffer vazio */
    }
    *out = rb->buf[rb->head];
    rb->head = (rb->head + 1) % rb->cap;
    rb->count--;
    return true;
}

__attribute__((noinline))
bool rb_pop_mask(RingBuffer *rb, int64_t *out) {
    if (rb->count == 0) {
        return false; /* buffer vazio */
    }
    *out = rb->buf[rb->head];
    rb->head = (rb->head + 1) & (rb->cap - 1);
    rb->count--;
    return true;
}

static double elapsed_ms(struct timespec start, struct timespec end) {
    return (double)(end.tv_sec - start.tv_sec) * 1000.0 +
           (double)(end.tv_nsec - start.tv_nsec) / 1e6;
}

int main(void) {
    /* 1. Inspeção de layout contíguo na stack (sem malloc!) */
    int64_t small_backing[4];
    RingBuffer small;
    rb_init(&small, small_backing, 4);

    printf("sizeof(RingBuffer) = %zu bytes\n", sizeof(RingBuffer));
    printf("sizeof(int64_t)    = %zu bytes (8 elementos por cache line de 64B)\n", sizeof(int64_t));
    printf("Enderecos contiguos do backing array:\n");
    for (size_t i = 0; i < 4; i++) {
        printf("  &buf[%zu] = %p\n", i, (void *)&small.buf[i]);
    }

    /* 2. Teste de wrap-around e invariantes */
    assert(rb_push_mask(&small, 10));
    assert(rb_push_mask(&small, 20));
    assert(rb_push_mask(&small, 30));
    assert(rb_push_mask(&small, 40));
    assert(!rb_push_mask(&small, 50)); /* deve recusar: cheio */

    int64_t v = 0;
    assert(rb_pop_mask(&small, &v) && v == 10);
    assert(rb_pop_mask(&small, &v) && v == 20);

    /* Agora head=2, tail=0 (wrap-around!) */
    assert(rb_push_mask(&small, 50));
    assert(rb_push_mask(&small, 60));
    assert(small.head == 2 && small.tail == 2 && small.count == 4);

    int64_t expected[4] = {30, 40, 50, 60};
    for (size_t i = 0; i < 4; i++) {
        assert(rb_pop_mask(&small, &v) && v == expected[i]);
    }
    assert(!rb_pop_mask(&small, &v)); /* deve recusar: vazio */
    printf("Wrap-around e invariantes FIFO: OK\n\n");

    /* 3. Micro-benchmark: 10M push+pop comparando % cap vs & (cap - 1) */
    enum { CAP = 1024, ITERS = 10000000 };
    int64_t backing[CAP];
    RingBuffer rb;

    struct timespec t0, t1;
    int64_t sink = 0;

    rb_init(&rb, backing, CAP);
    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (int64_t i = 0; i < ITERS; i++) {
        rb_push_mod(&rb, i);
        int64_t out = 0;
        rb_pop_mod(&rb, &out);
        sink += out;
    }
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double ms_mod = elapsed_ms(t0, t1);

    rb_init(&rb, backing, CAP);
    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (int64_t i = 0; i < ITERS; i++) {
        rb_push_mask(&rb, i);
        int64_t out = 0;
        rb_pop_mask(&rb, &out);
        sink += out;
    }
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double ms_mask = elapsed_ms(t0, t1);

    printf("10M push+pop (modulo %% cap):    %.2f ms (%.2f ns/op)\n",
           ms_mod, (ms_mod * 1e6) / (double)ITERS);
    printf("10M push+pop (mask & (cap-1)):  %.2f ms (%.2f ns/op)\n",
           ms_mask, (ms_mask * 1e6) / (double)ITERS);
    printf("Checksum (evita dead-code elim): %lld\n", (long long)sink);
    return 0;
}
