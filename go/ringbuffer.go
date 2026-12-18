package ringbuffer

// SliceQueue implementa uma fila FIFO ingênua usando reslicing (data = data[1:]).
// Problema: cada Pop avança o ponteiro do slice, encolhendo a capacidade útil restante
// até forçar novas alocações do backing array no heap (e reter memória/referências).
type SliceQueue struct {
	data []int64
}

func NewSliceQueue(initialCap int) *SliceQueue {
	return &SliceQueue{data: make([]int64, 0, initialCap)}
}

func (q *SliceQueue) Push(v int64) {
	q.data = append(q.data, v)
}

func (q *SliceQueue) Pop() (int64, bool) {
	if len(q.data) == 0 {
		return 0, false
	}
	v := q.data[0]
	q.data = q.data[1:]
	return v, true
}

func (q *SliceQueue) Len() int { return len(q.data) }
func (q *SliceQueue) Cap() int { return cap(q.data) }

// RingBuffer implementa uma fila FIFO O(1) de capacidade fixa em memória contígua.
// Zero alocações no hot path (Push/Pop).
type RingBuffer struct {
	buf   []int64
	head  int
	tail  int
	count int
	mask  int // usado quando cap é potência de 2; -1 para módulo genérico
}

func NewRingBuffer(capacity int) *RingBuffer {
	if capacity <= 0 {
		panic("capacity must be > 0")
	}
	mask := -1
	if capacity&(capacity-1) == 0 {
		mask = capacity - 1
	}
	return &RingBuffer{
		buf:  make([]int64, capacity),
		mask: mask,
	}
}

func (rb *RingBuffer) Push(v int64) bool {
	if rb.count == len(rb.buf) {
		return false
	}
	rb.buf[rb.tail] = v
	if rb.mask >= 0 {
		rb.tail = (rb.tail + 1) & rb.mask
	} else {
		rb.tail = (rb.tail + 1) % len(rb.buf)
	}
	rb.count++
	return true
}

func (rb *RingBuffer) Pop() (int64, bool) {
	if rb.count == 0 {
		return 0, false
	}
	v := rb.buf[rb.head]
	if rb.mask >= 0 {
		rb.head = (rb.head + 1) & rb.mask
	} else {
		rb.head = (rb.head + 1) % len(rb.buf)
	}
	rb.count--
	return v, true
}

func (rb *RingBuffer) Len() int { return rb.count }
func (rb *RingBuffer) Cap() int { return len(rb.buf) }

// StackFixedRing demonstra um Ring Buffer com array fixo embutido na struct.
// Execute `go build -gcflags="-m"` para comparar o escape analysis com NewRingBuffer.
type StackFixedRing struct {
	buf   [16]int64
	head  int
	tail  int
	count int
}

func LocalStackSum() int64 {
	var r StackFixedRing
	for i := int64(0); i < 16; i++ {
		r.buf[r.tail] = i
		r.tail = (r.tail + 1) & 15
		r.count++
	}
	var sum int64
	for r.count > 0 {
		sum += r.buf[r.head]
		r.head = (r.head + 1) & 15
		r.count--
	}
	return sum
}
