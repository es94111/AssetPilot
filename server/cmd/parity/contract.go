package main

import (
	"bytes"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net/http"
	"slices"
	"strings"

	"github.com/pb33f/libopenapi"
	validator "github.com/pb33f/libopenapi-validator"
	"github.com/pb33f/libopenapi-validator/config"
	"github.com/pb33f/libopenapi-validator/content"
)

var errContract = errors.New("OpenAPI")

type contract struct {
	validator validator.Validator
	total     int
	failures  []string
}

func newContract(spec []byte) (*contract, error) {
	doc, err := libopenapi.NewDocument(spec)
	if err != nil {
		return nil, errors.New("無法讀取 OpenAPI 文件")
	}
	v, errs := validator.NewValidator(doc,
		config.WithFormatAssertions(),
		config.WithStandardBodyDecoders(),
		config.WithBodyDecoder("application/json", content.DecoderFunc(decodeJSON)),
		config.WithBodyDecoder("application/*+json", content.DecoderFunc(decodeJSON)),
		config.WithBodyDecoder("image/*", content.BinaryDecoder()),
		config.WithBodyDecoder("application/zip", content.BinaryDecoder()),
		config.WithBodyDecoder("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", content.BinaryDecoder()),
		config.WithRejectUnsupportedBodyContent(),
	)
	if len(errs) != 0 || v == nil {
		return nil, errors.New("無法建立 OpenAPI 驗證器")
	}
	return &contract{validator: v}, nil
}

// The default decoder treats an empty body and a JSON null as absent, bypassing
// required object fields. Only accept an explicit null when the schema permits it.
func decodeJSON(input *content.DecodeInput) (any, error) {
	var value any
	if err := json.UnmarshalRead(input.Body, &value); err != nil {
		return nil, err
	}
	if value == nil && (input.Schema == nil || !slices.Contains(input.Schema.Type, "null")) {
		return nil, errors.New("unexpected JSON null")
	}
	return value, nil
}

func (c *contract) inspect(side string) func(string, *http.Request, *http.Response, []byte) {
	return func(name string, req *http.Request, res *http.Response, body []byte) {
		c.total++
		response := *res
		response.Body = io.NopCloser(bytes.NewReader(body))
		ok, issues := c.validator.ValidateHttpResponse(req, &response)
		if ok && len(issues) == 0 {
			return
		}
		// Never print library errors, URLs or instance paths. They may include credentials.
		reason := "validation failed"
		if len(issues) > 0 {
			first := issues[0]
			reason = fmt.Sprintf("%s/%s L%d", first.ValidationType, first.ValidationSubType, first.SpecLine)
			if len(first.SchemaValidationErrors) > 0 {
				reason += " " + first.SchemaValidationErrors[0].KeywordLocation
			}
		}
		c.failures = append(c.failures, fmt.Sprintf("[%s %s] %d %s", side, name, res.StatusCode, reason))
	}
}

func (c *contract) result(want int) error {
	if c.total != want {
		return fmt.Errorf("OpenAPI 僅檢查 %d/%d 筆回應", c.total, want)
	}
	if len(c.failures) > 0 {
		return fmt.Errorf("%w %d/%d 筆回應不符規格\n%s", errContract, len(c.failures), c.total, strings.Join(c.failures, "\n"))
	}
	return nil
}
