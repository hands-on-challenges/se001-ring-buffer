package ringbuffer

import "testing"

func TestRingBufferWrapAround(t *testing.T) {
	rb := NewRingBuffer(4)

	for _, v := range []int64{10, 20, 30, 40} {
		if !rb.Push(v) {
			t.Fatalf("Push(%d) falhou inesperadamente", v)
		}
	}
	if rb.Push(50) {
		t.Fatal("esperava falha ao inserir em buffer cheio")
	}

	for _, want := range []int64{10, 20} {
		got, ok := rb.Pop()
		if !ok || got != want {
			t.Fatalf("Pop() = (%d, %v), esperava (%d, true)", got, ok, want)
		}
	}

	// Wrap-around: tail volta para 0 e 1
	for _, v := range []int64{50, 60} {
		if !rb.Push(v) {
			t.Fatalf("Push(%d) apos wrap-around falhou", v)
		}
	}

	for _, want := range []int64{30, 40, 50, 60} {
		got, ok := rb.Pop()
		if !ok || got != want {
			t.Fatalf("Pop() = (%d, %v), esperava (%d, true)", got, ok, want)
		}
	}
	if _, ok := rb.Pop(); ok {
		t.Fatal("esperava falha ao remover de buffer vazio")
	}
}

func TestSliceQueueRetention(t *testing.T) {
	q := NewSliceQueue(16)
	// Mantém sempre 8 elementos ativos, mas faz 100.000 ciclos de Push+Pop.
	for i := int64(0); i < 8; i++ {
		q.Push(i)
	}
	initialCap := q.Cap()
	reallocs := 0
	prevCap := initialCap

	for i := int64(0); i < 100000; i++ {
		q.Push(i)
		_, _ = q.Pop()
		if q.Cap() != prevCap {
			reallocs++
			prevCap = q.Cap()
		}
	}

	t.Logf("SliceQueue após 100k ciclos mantendo len=%d: cap inicial=%d, cap final=%d, mudancas de cap=%d",
		q.Len(), initialCap, q.Cap(), reallocs)

	if reallocs == 0 {
		t.Fatal("esperava múltiplas realocações na SliceQueue")
	}
}

func BenchmarkSliceQueue_PushPop(b *testing.B) {
	q := NewSliceQueue(1024)
	// Pré-aquece com 64 itens (simulando janela de rate limiter)
	for i := int64(0); i < 64; i++ {
		q.Push(i)
	}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		q.Push(int64(i))
		_, _ = q.Pop()
	}
}

func BenchmarkRingBuffer_PushPop(b *testing.B) {
	rb := NewRingBuffer(1024)
	for i := int64(0); i < 64; i++ {
		rb.Push(i)
	}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		rb.Push(int64(i))
		_, _ = rb.Pop()
	}
}
