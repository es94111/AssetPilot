package parity

import (
	"bytes"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
)

func TestArchiveRelay(t *testing.T) {
	side := &Side{Inputs: map[string]string{"backupPhrase": "local archive test"}}
	restore := Case{Method: "POST", Path: "/api/database/import", Replay: "apb"}
	if _, _, err := side.replayArchive(restore); err == nil {
		t.Fatal("replayed absent archive")
	}
	body := []byte("APB1" + strings.Repeat("a", 56))
	headers := http.Header{"Content-Disposition": {`attachment; filename="assetpilot-postgres-backup-20261222000102-cfa30ec6-ae63-4b7b-9f44-b7200f4c1621.apb"`}, "Content-Type": {"application/octet-stream"}}
	response := &http.Response{Header: headers}
	download := Case{Method: "POST", Path: "/api/database/export"}
	if _, _, err := side.captureBackup(download, response, body); err == nil {
		t.Fatal("missing length accepted")
	}
	headers.Set("Content-Length", strconv.Itoa(len(body)))
	if _, _, err := side.captureBackup(download, response, body); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(headers.Get("Content-Disposition"), "20261222000102-[uuid]") {
		t.Fatal("timestamp lost")
	}
	for _, invalid := range []Case{{Method: "POST", Path: "/api/other", Replay: "apb"}, {Method: "POST", Path: restore.Path, Replay: "apb", Raw: []byte{1}}} {
		if _, _, err := side.replayArchive(invalid); err == nil {
			t.Fatal("unexpected replay accepted")
		}
	}
	payload, contentType, err := side.replayArchive(restore)
	if err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(restore.Method, restore.Path, payload)
	req.Header.Set("Content-Type", contentType)
	file, _, err := req.FormFile("file")
	if err != nil {
		t.Fatal(err)
	}
	got, err := io.ReadAll(file)
	if file.Close() != nil || err != nil || !bytes.Equal(got, body) || req.FormValue("passphrase") != side.Inputs["backupPhrase"] {
		t.Fatal("invalid restore payload")
	}
}
