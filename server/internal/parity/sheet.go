package parity

import (
	"bytes"
	"encoding/csv"
	"errors"
	"mime"
	"unicode/utf8"

	"github.com/xuri/excelize/v2"
)

const xlsxType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

type table struct {
	Name    string     `json:"name"`
	Rows    [][]string `json:"rows"`
	Types   [][]string `json:"types,omitempty"`
	Display [][]string `json:"display,omitempty"`
}

// Compare the contents of the one-sheet exports, independent of ZIP metadata,
// shared string indices and CSV quoting. These routes emit values, never formulas.
func readSheet(format, contentType string, body []byte) (table, error) {
	media, _, err := mime.ParseMediaType(contentType)
	if err != nil {
		return table{}, err
	}
	if format == "csv" && media == "text/csv" && utf8.Valid(body) {
		reader := csv.NewReader(bytes.NewReader(bytes.TrimPrefix(body, []byte("\ufeff"))))
		rows, err := reader.ReadAll()
		if err != nil || len(rows) == 0 {
			return table{}, errors.New("invalid CSV")
		}
		return table{Rows: rows}, nil
	}
	if format != "xlsx" || media != xlsxType {
		return table{}, errors.New("incorrect export type")
	}
	book, err := excelize.OpenReader(bytes.NewReader(body), excelize.Options{UnzipSizeLimit: 32 << 20, UnzipXMLSizeLimit: 8 << 20})
	if err != nil {
		return table{}, err
	}
	out, err := workbookCells(book)
	return out, errors.Join(err, book.Close())
}

func workbookCells(book *excelize.File) (table, error) {
	names := book.GetSheetList()
	if len(names) != 1 {
		return table{}, errors.New("unexpected sheet count")
	}
	name := names[0]
	rows, err := book.GetRows(name, excelize.Options{RawCellValue: true})
	if err != nil || len(rows) == 0 {
		return table{}, errors.New("missing worksheet data")
	}
	types := make([][]string, len(rows))
	display := make([][]string, len(rows))
	for r, row := range rows {
		types[r] = make([]string, len(row))
		display[r] = make([]string, len(row))
		for col, value := range row {
			cell, err := excelize.CoordinatesToCellName(col+1, r+1)
			if err != nil {
				return table{}, err
			}
			formula, err := book.GetCellFormula(name, cell)
			if err != nil || formula != "" {
				return table{}, errors.New("unexpected export formula")
			}
			kind, err := book.GetCellType(name, cell)
			if err != nil {
				return table{}, err
			}
			switch {
			case value == "":
				types[r][col] = "blank"
			case kind == excelize.CellTypeInlineString || kind == excelize.CellTypeSharedString:
				types[r][col] = "text"
			case kind == excelize.CellTypeNumber || kind == excelize.CellTypeUnset:
				types[r][col] = "number"
			case kind == excelize.CellTypeDate:
				types[r][col] = "date"
			case kind == excelize.CellTypeBool:
				types[r][col] = "bool"
			default:
				return table{}, errors.New("unexpected export cell type")
			}
			// A date and its serial number can share the same raw value and type.
			// Keep both representations so rounding cannot hide a value change.
			display[r][col], err = book.GetCellValue(name, cell)
			if err != nil {
				return table{}, err
			}
		}
	}
	return table{Name: name, Rows: rows, Types: types, Display: display}, nil
}
