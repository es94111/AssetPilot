package main

import (
	"context"
	"errors"
	"os"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/sealed"
)

const sealUsage = `用法：
  assetpilot backup:seal --input=<資料夾> --output=<檔案.age>

用備份公鑰（ASSETPILOT_BACKUP_RECIPIENT）把整個資料夾上鎖成一個檔案，給另外寫的備份工作使用。
打開時用離線保存的私鑰：age --decrypt -i <私鑰檔> -o <檔案.tar> <檔案.age>`

// seal 不讀設定檔，也不連資料庫，可以在備份工作的容器裡單獨執行。
func seal(ctx context.Context, env config.Env, args []string) error {
	given, err := parse(args, map[string]bool{"--input": true, "--output": true})
	if err == nil && (given["--input"] == "" || given["--output"] == "") {
		err = wrong("需要 --input 與 --output")
	}
	if err != nil {
		return errors.New(err.Error() + "\n\n" + sealUsage)
	}
	to, err := sealed.Recipient(env)
	if err != nil {
		return err
	}
	if to == nil { // 不能當成不用上鎖，後面的步驟會以為已經做完
		return errors.New("沒有設定 " + sealed.RecipientVar)
	}
	out, err := os.OpenFile(given["--output"], os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o644) // 已經上鎖，讓負責上傳的帳號讀得到
	if err != nil {
		return err
	}
	if err := errors.Join(sealed.WriteDir(ctx, out, to, given["--input"]), out.Close()); err != nil {
		return errors.Join(err, os.Remove(given["--output"]))
	}
	return nil
}
