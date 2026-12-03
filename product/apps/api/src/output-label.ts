// Gallery, archive and search queries use the same effective name for current and legacy rows.
export const outputLabelSql = `coalesce(g.display_name, nullif(nullif(btrim(
  CASE
    WHEN j.tool_id='outfit' AND jsonb_typeof(i.metadata->'title')='string' THEN i.metadata->>'title'
    WHEN j.tool_id IN ('revision','knit') AND jsonb_typeof(i.metadata->'label')='string' THEN i.metadata->>'label'
  END
),''),i.item_key),i.label)`;
