if (location.hostname !== "jwts.hitwh.edu.cn") return null;
const docs = [document];
for (const doc of docs) {
    for (const f of doc.querySelectorAll("frame,iframe")) {
        try {
            const child = f.contentDocument;
            if (child?.location.origin === location.origin && !docs.includes(child) && docs.length < 16) docs.push(child);
        } catch {}
    }
    if (doc.location.pathname.split(";")[0].replace(/\/$/, "") !== "/kjscx/queryKjs") continue;
    const clean = s => String(s || "").replace(/\s/g,"").replace(/，/g,",");
    const days = Array.from("一二三四五六日", d => "星期"+d);
    const form = doc.querySelector("#queryform");
    const field = k => form?.elements.namedItem(k);
    const week = field("pageZc1")?.value || "";
    if (week && field("pageZc2")?.value && field("pageZc2").value !== week) continue;
    const building = field("pageLhdm")?.selectedOptions?.[0]?.textContent?.trim() || "";
    for (const table of doc.querySelectorAll("table")) {
        const [first,periods,...rest] = [...table.rows];
        if (first?.cells.length !== 8 || periods?.cells.length !== 43 ||
            !days.every((d,i) => clean(first.cells[i+1].textContent) === d && first.cells[i+1].colSpan === 6)) continue;
        const slots = ["1,2","3,4","5,6","7,8","9,10","11,12"];
        if (![...periods.cells].slice(1).every((c,i)=>clean(c.textContent)===slots[i%6])) continue;
        const rows = [["rooms-v1", ...days, building, week, field("pageXnxq")?.value || ""]];
        for (const row of rest) {
            const cells = [...row.cells];
            if (!cells.length || (cells.length===1 && cells[0].colSpan===43)) continue;
            if (cells.length !== 43 || cells.some(c => c.rowSpan !== 1 || c.colSpan !== 1) || !clean(cells[0].textContent)) return null;
            rows.push([cells[0].textContent.trim(), ...cells.slice(1).map(c => {
                const icon = c.querySelector('[class*="kjs_icon"],img,i,span[title]');
                return !icon && ["","-","—"].includes(clean(c.textContent)) ? "0" : "1";
            })]);
        }
        if (rows.length > 1) return rows;
    }
}
return null;
