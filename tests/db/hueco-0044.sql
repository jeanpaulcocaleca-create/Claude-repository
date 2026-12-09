-- TEST ONLY · a number held by a version built on another branch (never pasted anywhere; not a migration).
-- Version 5 («Menos consultas», migration 0045) was built while version 4 («Avisos», migration 0044) was built on another
-- branch from an earlier head. canopy.migration_begin(45) refuses unless 44 is the last one applied, so on a tree without
-- 0044 the test databases mark 44 as applied (no object of 0044 is created: 0045 uses none) right before 0045
-- (tests/build-db.sh and tests/tools/snapshot-known.sh). The chained reversal tests take the mark away after reverting 0045
-- (tests/db/hueco-0044-quitar.sql), where an integrated tree reverts 0044 itself.
-- AT INTEGRATION (0044 present): delete this file and tests/db/hueco-0044-quitar.sql, and replace every include of
-- hueco-0044-quitar.sql with supabase/tools/reversion-0044.sql (docs/ACTIVACION-CONSULTAS.md, «Para quien integra»).
insert into canopy.migrations (version, name)
  select 44, 'hueco_version_4_otra_rama' where not exists (select 1 from canopy.migrations where version = 44);
