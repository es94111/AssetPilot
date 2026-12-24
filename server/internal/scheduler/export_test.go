package scheduler

import (
	"context"
	"log/slog"
	"time"
)

// Job 讓測試用假的工作檢查排程的行為。
type Job struct {
	Name         string
	Every, Limit time.Duration
	AtStart      bool
	Wake         <-chan struct{}
	Run          func(context.Context) error
}

func NewTest(log *slog.Logger, ready func() error, jobs ...Job) *Scheduler {
	s := &Scheduler{log: log, ready: ready}
	for _, j := range jobs {
		s.jobs = append(s.jobs, job{j.Name, j.Every, j.AtStart, j.Limit, j.Wake, j.Run})
	}
	return s
}

// RunOnce 依序把每項工作各做一輪。
func (s *Scheduler) RunOnce(ctx context.Context) {
	for _, j := range s.jobs {
		s.once(ctx, j)
	}
}

// Plan 列出每項工作的間隔，啟動時先做一次的加上星號。
func (s *Scheduler) Plan() map[string]string {
	out := map[string]string{}
	for _, j := range s.jobs {
		out[j.name] = j.every.String()
		if j.atStart {
			out[j.name] += "*"
		}
	}
	return out
}
