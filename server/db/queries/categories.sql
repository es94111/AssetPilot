-- name: CategoriesList :many
-- 順位相同時照名稱排，每次讀到的次序才會一樣。
SELECT id, name, type, color, is_default, sort_order, parent_id
FROM categories WHERE user_id = @user_id ORDER BY sort_order, name, id;

-- name: CategoriesListUsed :many
-- 多算直接記在這個分類的交易：全部幾筆，以及 date_from 到 date_to 幾筆。交易只讀一次，不逐個分類查。
SELECT c.id, c.name, c.type, c.color, c.is_default, c.sort_order, c.parent_id,
       COALESCE(u.used_count, 0)::bigint AS used_count, COALESCE(u.used_this_year, 0)::bigint AS used_this_year
FROM categories c
LEFT JOIN (
  SELECT t.category_id, count(*) AS used_count, count(*) FILTER (WHERE t.date >= @date_from::text AND t.date <= @date_to::text) AS used_this_year
  FROM transactions t WHERE t.user_id = @user_id GROUP BY t.category_id
) u ON u.category_id = c.id
WHERE c.user_id = @user_id ORDER BY c.sort_order, c.name, c.id;

-- name: CategoriesGet :one
SELECT id, name, type, color, is_default, sort_order, parent_id
FROM categories WHERE id = @id AND user_id = @user_id;

-- name: CategoriesChildren :many
SELECT id, type FROM categories WHERE user_id = @user_id AND parent_id = @parent_id::text;

-- name: CategoriesByIDs :many
SELECT id, type, parent_id FROM categories WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: CategoriesNameTaken :one
-- 同一層的名稱不可重複。父分類看收支類型，子分類看父分類。沒有唯一索引，要先取得 categories 鎖。
SELECT EXISTS (
  SELECT 1 FROM categories
  WHERE user_id = @user_id AND name = @name AND id <> @except_id
    AND CASE WHEN @parent_id::text = '' THEN type = @type AND COALESCE(parent_id, '') = ''
             ELSE parent_id = @parent_id::text END
);

-- name: CategoriesInsert :exec
INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id)
SELECT @id::text, @user_id::text, @name::text, @type::text, @color::text, 0,
       COALESCE(MAX(sort_order), 0) + 1, @parent_id::text
FROM categories WHERE user_id = @user_id::text;

-- name: CategoriesUpdate :exec
UPDATE categories SET name = @name, type = @type, color = @color::text, parent_id = @parent_id::text
WHERE id = @id AND user_id = @user_id;

-- name: CategoriesClearInvoiceItems :exec
UPDATE expense_invoice_items SET category_id = NULL WHERE user_id = @user_id AND category_id = @category_id::text;

-- name: CategoriesUsed :one
SELECT EXISTS (SELECT 1 FROM transactions WHERE user_id = @user_id AND category_id = ANY(@category_ids::text[]));

-- name: CategoriesDelete :exec
DELETE FROM categories WHERE user_id = @user_id AND id = ANY(@ids::text[]);

-- name: CategoriesSetOrder :exec
UPDATE categories c SET sort_order = v.sort_order
FROM (SELECT unnest(@ids::text[]) AS id, unnest(@sort_orders::bigint[]) AS sort_order) v
WHERE c.id = v.id AND c.user_id = @user_id;

-- name: CategoriesForgetDeletedDefaults :exec
DELETE FROM deleted_defaults WHERE user_id = @user_id;
