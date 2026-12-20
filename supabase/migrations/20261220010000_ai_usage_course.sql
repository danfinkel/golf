-- Course lookups: the course-overview Edge Function asks Gemini, with
-- Google Search, about a course once per course per phone. Each lookup is
-- recorded in ai_usage and counts against the same daily cap as coach
-- questions.

alter table public.ai_usage drop constraint ai_usage_subject_check;
alter table public.ai_usage add constraint ai_usage_subject_check
  check (subject in ('round', 'practice', 'course'));
