package imports

import (
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// 匯入進度的階段，對應 ImportProgressPhase。
const (
	PhaseParsing    = "parsing"
	PhaseValidating = "validating"
	PhaseAutoCreate = "auto_create"
	PhaseWriting    = "writing"
	PhasePairing    = "pairing"
	PhaseFinalizing = "finalizing"
)

const (
	finishedTTL = 5 * time.Second // 完成後再保留 5 秒，讓畫面讀得到結果
	maxFinished = 1000
)

// Progress 對應 ImportProgressState。CompletedAt 為 nil 代表還在進行。
type Progress struct {
	Processed   int    `json:"processed"`
	Total       int    `json:"total"`
	Phase       string `json:"phase"`
	StartedAt   int64  `json:"startedAt"`
	CompletedAt *int64 `json:"completedAt"`
}

// State 對應 lib/transactionImportState.ts 的 importLocks 與 importProgress。
//
// 帳戶、分類、交易與對帳匯入共用同一份，同一個資料擁有者同時只能跑一個。
// 一律用 OwnerID 當鍵，共用帳本的兩個成員才會互相排除。
// 股票與股利匯入在 Node 有各自的鎖，不使用這一份。
type State struct {
	now      func() time.Time
	mu       sync.Mutex
	running  map[string]*Run // 只有進行中的匯入，結束就移除，筆數不會超過同時處理的請求數
	finished *httpapi.TTLMap[string, Progress]
}

// StateFrom 回傳整個程式共用的一份。
func StateFrom(d *core.Deps) *State { return core.Shared(d, newState) }

func newState(d *core.Deps) *State {
	return &State{
		now: d.Now, running: map[string]*Run{},
		finished: httpapi.NewTTLMap[string, Progress](finishedTTL, maxFinished, d.Now),
	}
}

// Begin 取得匯入鎖並開始計算進度，階段是 parsing。已有匯入進行中時回傳 false。
//
// 拿到之後立刻 defer run.Close()，提早回傳、出錯或 panic 都會放開鎖：
//
//	run, ok := imports.StateFrom(d).Begin(id.OwnerID, len(rows))
//	if !ok {
//		return nil, httpapi.RejectBody(http.StatusConflict, ...)
//	}
//	defer run.Close()
func (s *State) Begin(ownerID string, total int) (*Run, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.running[ownerID] != nil {
		return nil, false
	}
	run := &Run{state: s, ownerID: ownerID, progress: Progress{
		Total: total, Phase: PhaseParsing, StartedAt: s.now().UnixMilli(),
	}}
	s.running[ownerID] = run
	return run, true
}

// Busy 對應 importLocks.has(userId)。
func (s *State) Busy(ownerID string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.running[ownerID] != nil
}

// Progress 對應 importProgress.get(userId)，沒有進行中或剛結束的匯入時回傳 false。
func (s *State) Progress(ownerID string) (Progress, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if run := s.running[ownerID]; run != nil && run.progress.CompletedAt == nil {
		return run.progress, true
	}
	return s.finished.Get(ownerID)
}

// Run 是一次進行中的匯入，持有該擁有者的匯入鎖。
type Run struct {
	state    *State
	ownerID  string
	progress Progress
}

// Update 更新已處理筆數與階段。交易因死結重跑時可以從 0 重新回報。
func (r *Run) Update(processed int, phase string) {
	r.state.mu.Lock()
	defer r.state.mu.Unlock()
	r.progress.Processed, r.progress.Phase = processed, phase
}

// Finish 記下成功的結果，之後 5 秒內仍讀得到。鎖要等 Close 才放開。
func (r *Run) Finish(processed, total int, phase string) {
	r.state.mu.Lock()
	defer r.state.mu.Unlock()
	r.finish(processed, total, phase)
}

// Fail 記下失敗的結果。和 Node 相同，筆數歸零，開始時間改成現在。
func (r *Run) Fail(total int, phase string) {
	r.state.mu.Lock()
	defer r.state.mu.Unlock()
	r.fail(total, phase)
}

// Close 放開匯入鎖。還沒呼叫 Finish 或 Fail 就視為失敗，進度才不會永遠顯示進行中。
// 可以重複呼叫。
func (r *Run) Close() {
	r.state.mu.Lock()
	defer r.state.mu.Unlock()
	if r.state.running[r.ownerID] != r {
		return
	}
	if r.progress.CompletedAt == nil {
		r.fail(r.progress.Total, PhaseFinalizing)
	}
	delete(r.state.running, r.ownerID)
}

func (r *Run) fail(total int, phase string) {
	r.progress.StartedAt = r.state.now().UnixMilli()
	r.finish(0, total, phase)
}

func (r *Run) finish(processed, total int, phase string) {
	at := r.state.now().UnixMilli()
	r.progress.Processed, r.progress.Total, r.progress.Phase, r.progress.CompletedAt = processed, total, phase, &at
	r.state.finished.Set(r.ownerID, r.progress)
}
