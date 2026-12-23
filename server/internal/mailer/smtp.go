package mailer

import (
	"context"
	"errors"
)

type smtpSettings struct {
	host           string
	port           int
	secure         bool
	user, password string
	from           string
}

func (s *Service) sendSMTP(context.Context, Message) (string, error) {
	return "", errors.New("尚未完成")
}
