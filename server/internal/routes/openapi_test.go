package routes

import (
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/pb33f/libopenapi"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// API 文件和實際的路由必須完全一致：不多、不少，參數名稱相同，每個操作有唯一的 operationId，
// 而且所有 $ref 都找得到。取代原本的 tools/check-openapi-drift.ts。
func TestDocumentMatchesRoutes(t *testing.T) {
	source, err := os.ReadFile(filepath.Join("..", "..", "..", "asset_openapi.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	doc, err := libopenapi.NewDocument(source)
	if err != nil {
		t.Fatal(err)
	}
	model, err := doc.BuildV3Model() // 無法解析的 $ref 在這裡回報
	if err != nil {
		t.Fatal(err)
	}
	documented, ids := map[string]bool{}, map[string]string{}
	for path, item := range model.Model.Paths.PathItems.FromOldest() {
		for method, op := range item.GetOperations().FromOldest() {
			name := strings.ToUpper(method) + " " + path
			documented[name] = true
			switch other, used := ids[op.OperationId]; {
			case op.OperationId == "":
				t.Errorf("%s 沒有 operationId", name)
			case used:
				t.Errorf("%s 和 %s 的 operationId 都是 %s", name, other, op.OperationId)
			}
			ids[op.OperationId] = name
		}
	}
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	Register(rt, &core.Deps{})
	registered := map[string]bool{}
	for _, op := range rt.Owned() {
		registered[op] = true
		if !documented[op] && !undocumented[op] {
			t.Errorf("%s 沒有寫進 asset_openapi.yaml，或參數名稱不同", op)
		}
	}
	for op := range documented {
		if !registered[op] {
			t.Errorf("asset_openapi.yaml 的 %s 沒有登記路由，或參數名稱不同", op)
		}
	}
}
