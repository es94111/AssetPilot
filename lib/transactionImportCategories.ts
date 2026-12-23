// 匯入交易時用名稱找出分類，以及自動建立分類。對應 Go 的 server/internal/imports/lookup.go，兩邊要一起改。

type Kind = "income" | "expense";
interface CategoryRow {
  id: string;
  name: string;
  type: string;
  parent_id?: string | null;
}
/** 寫入一個分類並回傳識別碼。shown 是回應列出的名稱。 */
type Insert = (name: string, shown: string, parentId: string) => string;

const SEPARATOR = " > ";
const keyOf = (kind: string, name: string) => kind + "\n" + name;

export class CategoryNames {
  /** 名稱是「上層 > 名稱」或只有名稱。 */
  private readonly ids = new Map<string, string>();
  private readonly parents = new Map<string, string>();

  /** 只寫名稱時先找父分類，沒有才找第一個同名的子分類，匯出檔裡的父分類就是這樣寫。 */
  constructor(categories: CategoryRow[]) {
    const names = new Map(categories.map((c) => [c.id, c.name]));
    const isChild = (c: CategoryRow) => !!c.parent_id && names.has(c.parent_id);
    for (const c of categories) {
      const key = keyOf(c.type, c.name);
      if (isChild(c) || this.parents.has(key)) continue;
      this.parents.set(key, c.id);
      this.ids.set(key, c.id);
    }
    for (const c of categories) {
      if (!isChild(c)) continue;
      this.ids.set(keyOf(c.type, names.get(c.parent_id!) + SEPARATOR + c.name), c.id);
      const key = keyOf(c.type, c.name);
      if (!this.ids.has(key)) this.ids.set(key, c.id);
    }
  }

  /** id 是收支類型相同的分類。other 是另一種類型的同名分類，舊資料可能掛在那裡。沒有時是空字串。 */
  find(kind: Kind, name: string): { id: string; other: string } {
    return {
      id: this.ids.get(keyOf(kind, name)) || "",
      other: this.ids.get(keyOf(kind === "income" ? "expense" : "income", name)) || "",
    };
  }

  /** 建立檔案裡的分類。 */
  create(kind: Kind, text: string, insert: Insert): void {
    const id = insert(text, text, "");
    this.parents.set(keyOf(kind, text), id);
    this.ids.set(keyOf(kind, text), id);
  }
}
