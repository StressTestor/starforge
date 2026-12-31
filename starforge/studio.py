"""The selection studio — a self-contained offline HTML page for inspecting a
candidate sweep instead of trusting one scalar.

Renders a compare grid where every candidate carries its raw scalar, its
per-subject de-biased score, a frontier badge, its rank within its own subject,
the metrics it leads on, and a bar per metric. Sort by Studio score / raw
scalar / subject, filter to the Pareto frontier, and pin/reject candidates into a
human-pins manifest you can export. Images are embedded (base64), so the page is
a single portable file. Output is deterministic: the same sweep yields the same
HTML, no timestamps in the body.
"""
from __future__ import annotations

import base64
import io
import json
from dataclasses import dataclass
from html import escape

from PIL import Image

from starforge.selection import Ranked, metric_keys, rank, subject_scaled

_METRIC_LABEL = {
    "tonal_range": "tonal",
    "thirds": "thirds",
    "focal_balance": "focal",
    "ring_separation": "ring",
    "color_harmony": "color",
    "busy_penalty": "busy",
    "subject_focus": "focus",
    "detail": "detail",
}


@dataclass(frozen=True)
class StudioCandidate:
    subject: str
    preset: str
    seed: int
    raw_total: float
    reasons: dict[str, float]
    image: Image.Image

    @property
    def key(self) -> str:
        return f"{self.subject}:{self.preset}:{self.seed}"


def _png_data_uri(image: Image.Image) -> str:
    buffer = io.BytesIO()
    image.save(buffer, format="PNG", optimize=True)
    return "data:image/png;base64," + base64.b64encode(buffer.getvalue()).decode("ascii")


def _bars(reasons: dict[str, float], scaled: dict[str, float], keys: tuple[str, ...]) -> str:
    rows = []
    for key in keys:
        pct = max(0.0, min(1.0, scaled[key])) * 100.0
        rows.append(
            f'<div class="bar"><span class="bl">{escape(_METRIC_LABEL.get(key, key))}</span>'
            f'<span class="bt"><span class="bf" style="width:{pct:.1f}%"></span></span>'
            f'<span class="bv">{reasons[key]:.0f}</span></div>'
        )
    return "".join(rows)


def _card(candidate: StudioCandidate, ranked: Ranked, scaled: dict[str, float], keys: tuple[str, ...],
          *, poster: bool, command: str | None) -> str:
    why = " · ".join(_METRIC_LABEL.get(metric, metric) for metric in ranked.why)
    frontier = '<span class="front">★ frontier</span>' if ranked.frontier else ""
    badge = '<span class="badge">Poster</span>' if poster else ""
    direct = (f'<details><summary>Render this pick</summary><code>{escape(command)}</code></details>'
              if command else "")
    subject = escape(candidate.subject.replace("-", " ").title())
    palette = escape(candidate.preset.replace("-", " ").title())
    return (
        f'<article class="card" data-subject="{escape(candidate.subject)}" '
        f'data-norm="{ranked.norm_total}" data-raw="{ranked.raw_total}" '
        f'data-frontier="{1 if ranked.frontier else 0}" data-key="{escape(candidate.key)}">'
        f'<div class="thumb"><img loading="lazy" src="{_png_data_uri(candidate.image)}" '
        f'alt="{escape(candidate.subject)} {candidate.seed}">'
        f'{badge}</div>'
        f'<div class="body">'
        f'<div class="title">{subject} <span>#{ranked.subject_rank}</span></div>'
        f'<div class="seed">{palette} · {candidate.seed}</div>'
        f'<details><summary>Studio <b>{ranked.norm_total:.2f}</b> · Raw {ranked.raw_total:.1f} {frontier}</summary>'
        f'<div class="why">Strengths · {escape(why)}</div>'
        f'<div class="bars">{_bars(candidate.reasons, scaled, keys)}</div></details>'
        f'{direct}'
        f'<div class="actions"><button class="pin" data-act="pin" aria-pressed="false">Pin</button>'
        f'<button class="rej" data-act="reject" aria-pressed="false">Reject</button></div>'
        f"</div></article>"
    )


def build_studio_page(
    candidates: list[StudioCandidate], *, title: str = "Starforge Studio", ranked: list[Ranked] | None = None,
    commands: dict[str, str] | None = None, settings: dict | None = None,
) -> str:
    if not candidates:
        raise ValueError("studio needs at least one candidate")

    rows = [c.reasons for c in candidates]
    subjects = [c.subject for c in candidates]
    # the metrics are data-driven (heuristic and studio curators emit different
    # reason sets), and the bars/scale/rank must all agree on the same set.
    keys = metric_keys(rows)
    # the caller (CLI) computes the ranking once and shares it for the manifest;
    # fall back to computing it here when called standalone.
    if ranked is None:
        ranked = rank(rows, subjects, raw_totals=[c.raw_total for c in candidates], keys=keys)
    scaled = subject_scaled(rows, subjects, keys)

    # default presentation order: Studio score, then raw, then key (stable)
    order = sorted(
        range(len(candidates)),
        key=lambda i: (-ranked[i].norm_total, -ranked[i].raw_total,
                       candidates[i].subject, candidates[i].preset, candidates[i].seed),
    )
    cards = "".join(
        _card(candidates[i], ranked[i], scaled[i], keys,
              poster=(commands is not None and i == order[0]),
              command=commands.get(candidates[i].key) if commands else None)
        for i in order
    )

    subjects_present = sorted({c.subject for c in candidates})
    frontier_count = sum(1 for r in ranked if r.frontier)
    options = "".join(f'<option value="{escape(s)}">{escape(s)}</option>' for s in subjects_present)
    summary = (
        f"{len(candidates)} candidates · {frontier_count} on the frontier · "
        f"{len(subjects_present)} subjects"
    )

    return (
        _SHELL.replace("__TITLE__", escape(title))
        .replace("__SUMMARY__", summary)
        .replace("__SETTINGS__", json.dumps(settings or {}, sort_keys=True).replace("<", "\\u003c"))
        .replace("__OPTIONS__", options)
        .replace("__CARDS__", cards)
    )


_SHELL = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>__TITLE__</title>
<style>
:root{color-scheme:dark;--bg:#0e0e11;--panel:#19191d;--line:#34343b;--text:#f5f4f2;--muted:#b8b8c1;--accent:#ffa663;--good:#80debe;--front:#ffba82;}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:14px/1.45 -apple-system,BlinkMacSystemFont,sans-serif}
main{width:min(1360px,calc(100% - 40px));margin:0 auto;padding:28px 0 48px}
header{display:flex;flex-wrap:wrap;gap:8px 20px;align-items:baseline;margin-bottom:14px}
h1{font:500 clamp(28px,4vw,42px)/1.2 Georgia,serif;letter-spacing:-.04em;margin:0}
h1:before{content:'✦ ';color:var(--accent)}
.sum{color:var(--muted);}
.toolbar{position:sticky;top:0;z-index:5;display:flex;flex-wrap:wrap;gap:10px;align-items:center;padding:12px 0;margin-bottom:14px;background:var(--bg);border-bottom:1px solid var(--line);}
.toolbar label{color:var(--muted);}
select,button{font:inherit;color:var(--text);background:var(--panel);border:1px solid var(--line);border-radius:7px;padding:7px 11px;cursor:pointer;}
button:hover{border-color:var(--accent);}
.toolbar .spacer{flex:1;}
.count{color:var(--muted);}
.count b{color:var(--good);}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(264px,100%),1fr));gap:16px;align-items:start;}
.card{border:1px solid var(--line);background:color-mix(in srgb,var(--panel) 86%,transparent);border-radius:10px;overflow:hidden;display:flex;flex-direction:column;transition:border-color .15s,opacity .15s;}
.card.pinned{border-color:var(--good);box-shadow:0 0 0 1px var(--good) inset;}
.card.rejected{opacity:.32;filter:grayscale(.6);}
.thumb{position:relative;background:#070708}
.thumb img{display:block;width:100%;height:clamp(160px,16vw,220px);object-fit:contain}
.badge{position:absolute;font-size:11px;font-weight:700;padding:3px 8px;border-radius:12px;left:9px;top:9px;color:#17130c;background:var(--accent)}
.body{padding:13px 15px;display:flex;flex-direction:column;gap:7px}
.title{font-size:16px;font-weight:600}
.title span,.seed{color:var(--muted);font-size:13px;font-weight:400}
.seed{margin-top:-5px;overflow-wrap:anywhere}
summary{color:var(--muted);cursor:pointer;font-size:13px}
summary:hover,summary b,.front{color:var(--accent)}
.front{float:right;font-size:12px}
.why{color:var(--muted);font-size:12px;margin:8px 0}
code{display:block;margin:8px 0;white-space:normal;overflow-wrap:anywhere;font-size:12px;background:var(--bg);padding:10px;border-radius:8px}
.bars{display:flex;flex-direction:column;gap:3px;margin-top:2px;}
.bar{display:grid;grid-template-columns:38px 1fr 30px;gap:6px;align-items:center;font-size:11px;color:var(--muted);}
.bt{height:7px;background:#0a1018;border-radius:4px;overflow:hidden;}
.bf{display:block;height:100%;background:linear-gradient(90deg,var(--accent),var(--front));}
.bv{text-align:right;color:var(--text);}
.actions{display:flex;gap:8px;margin-top:3px;}
.actions button{flex:1;padding:7px;font-size:13px;}
@media(max-width:620px){.toolbar{position:static}.toolbar .spacer{display:none}}
.card.pinned .pin{border-color:var(--good);color:var(--good);}
.card.rejected .rej{border-color:var(--accent);color:var(--accent);}
.hidden{display:none !important;}
footer{margin-top:26px;color:var(--muted);font-size:12px;text-align:center;}
</style>
</head>
<body>
<main>
<header><h1>__TITLE__</h1><span class="sum">__SUMMARY__</span></header>
<div class="toolbar">
<label>Sort <select id="sort">
<option value="norm">Studio score</option>
<option value="raw">Raw score</option>
<option value="subject">By subject</option>
</select></label>
<label>Subject <select id="subject"><option value="">All</option>__OPTIONS__</select></label>
<label><input type="checkbox" id="frontier"> Frontier only</label>
<span class="spacer"></span>
<span class="count"><b id="pinCount">0</b> pinned</span>
<button id="export" disabled>Export pins</button>
</div>
<div class="grid" id="grid">__CARDS__</div>
<footer>Studio scores compare each pick with its own subject. A frontier pick has no rival that matches or beats it on every metric and beats it on at least one. Export pins to keep your choices.</footer>
</main>
<script type="application/json" id="settings">__SETTINGS__</script>
<script>
(function(){
var grid=document.getElementById('grid');
var cards=Array.prototype.slice.call(grid.querySelectorAll('.card'));
var pinned=new Set(),rejected=new Set();
function applyFilter(){
var subj=document.getElementById('subject').value;
var frontOnly=document.getElementById('frontier').checked;
cards.forEach(function(c){
var ok=(!subj||c.dataset.subject===subj)&&(!frontOnly||c.dataset.frontier==='1');
c.classList.toggle('hidden',!ok);
});
}
function applySort(){
var mode=document.getElementById('sort').value;
var sorted=cards.slice().sort(function(a,b){
if(mode==='subject'){
var s=a.dataset.subject.localeCompare(b.dataset.subject);
if(s!==0)return s;
return parseFloat(b.dataset.norm)-parseFloat(a.dataset.norm);
}
var k=mode==='raw'?'raw':'norm';
return parseFloat(b.dataset[k])-parseFloat(a.dataset[k]);
});
sorted.forEach(function(c){grid.appendChild(c);});
}
grid.addEventListener('click',function(e){
var btn=e.target.closest('button[data-act]');if(!btn)return;
var card=btn.closest('.card'),key=card.dataset.key,act=btn.dataset.act;
if(act==='pin'){
if(pinned.has(key)){pinned.delete(key);card.classList.remove('pinned');}
else{pinned.add(key);rejected.delete(key);card.classList.add('pinned');card.classList.remove('rejected');}
}else{
if(rejected.has(key)){rejected.delete(key);card.classList.remove('rejected');}
else{rejected.add(key);pinned.delete(key);card.classList.add('rejected');card.classList.remove('pinned');}
}
card.querySelector('.pin').setAttribute('aria-pressed',pinned.has(key));
card.querySelector('.pin').textContent=pinned.has(key)?'Pinned':'Pin';
card.querySelector('.rej').setAttribute('aria-pressed',rejected.has(key));
card.querySelector('.rej').textContent=rejected.has(key)?'Rejected':'Reject';
document.getElementById('pinCount').textContent=pinned.size;
document.getElementById('export').disabled=!pinned.size;
});
document.getElementById('export').addEventListener('click',function(){
var pins=[];
cards.forEach(function(card){
var key=card.dataset.key;
if(!pinned.has(key))return;
var p=key.split(':');
pins.push({subject:p[0],preset:p[1],seed:Number(p[2])});
});
var data=JSON.parse(document.getElementById('settings').textContent);
data.pins=pins;
var blob=new Blob([JSON.stringify(data,null,2)],{type:'application/json'});
var a=document.createElement('a');a.href=URL.createObjectURL(blob);a.download='starforge_pins.json';a.click();setTimeout(function(){URL.revokeObjectURL(a.href);},1000);
});
['sort','subject','frontier'].forEach(function(id){document.getElementById(id).addEventListener('change',function(){applyFilter();applySort();});});
applySort();
})();
</script>
</body>
</html>
"""
