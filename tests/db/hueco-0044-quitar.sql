-- TEST ONLY · takes away the mark of tests/db/hueco-0044.sql (a number held by version 4, built on another branch), so a
-- chained reversal test can go on below 0045 as an integrated tree does with supabase/tools/reversion-0044.sql.
-- AT INTEGRATION: every include of this file becomes \ir ../../supabase/tools/reversion-0044.sql, and this file goes.
delete from canopy.migrations where version = 44 and name = 'hueco_version_4_otra_rama';
