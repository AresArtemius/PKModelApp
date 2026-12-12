// Archived experiment only. Not a deployable function for the PK Management release.
import { handle } from './handler.mjs';

Deno.serve((request: Request) => handle(request, {
  url: Deno.env.get('SUPABASE_URL'),
  anonKey: Deno.env.get('SUPABASE_ANON_KEY'),
  apiKey: Deno.env.get('OPENAI_API_KEY'),
  model: Deno.env.get('CASTING_EXTRACTION_MODEL'),
}));
