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
  /** 識別碼對應匯入時會找到的分類，重複的同名分類會是同一個。 */
  private readonly same = new Map<string, string>();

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
    for (const c of categories) {
      const name = isChild(c) ? names.get(c.parent_id!) + SEPARATOR + c.name : c.name;
      this.same.set(c.id, this.ids.get(keyOf(c.type, name)) || "");
    }
  }

  canonical(id: string): string {
    return this.same.get(id) || "";
  }

  /** id 是收支類型相同的分類。other 是另一種類型的同名分類，舊資料可能掛在那裡。沒有時是空字串。 */
  find(kind: Kind, name: string): { id: string; other: string } {
    return {
      id: this.ids.get(keyOf(kind, name)) || "",
      other: this.ids.get(keyOf(kind === "income" ? "expense" : "income", name)) || "",
    };
  }

  /**
   * 建立檔案裡的分類。「餐飲 > 午餐」會建立兩層，已經有的父分類直接沿用。
   *
   * 新建的子分類只能用完整的寫法找到。同一份檔案另外寫的「午餐」是父分類，不能掛到這個子分類。
   */
  create(kind: Kind, text: string, insert: Insert): void {
    const at = text.indexOf(SEPARATOR);
    const parent = at < 0 ? "" : text.slice(0, at).trim();
    const name = at < 0 ? "" : text.slice(at + SEPARATOR.length).trim();
    const addParent = (parentName: string) => {
      const id = insert(parentName, parentName, "");
      this.parents.set(keyOf(kind, parentName), id);
      this.ids.set(keyOf(kind, parentName), id);
      return id;
    };
    if (!parent || !name) {
      addParent(text);
      return;
    }
    const parentId = this.parents.get(keyOf(kind, parent)) || addParent(parent);
    this.ids.set(keyOf(kind, text), insert(name, text, parentId));
  }
}
