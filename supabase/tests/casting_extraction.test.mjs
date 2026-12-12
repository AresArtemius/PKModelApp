import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../prototypes/casting-requirements/handler.mjs';

const env = { url: 'https://local.invalid', anonKey: 'test', apiKey: 'dummy', model: 'test-model' };
const description = 'рост 170–175';
const request = (body = { description }) => new Request(env.url, {
  method: 'POST', headers: { authorization: 'Bearer fake-session' }, body: JSON.stringify(body),
});

test('refuse profile data, missing key and unauthorized users before model call', async () => {
  const never = () => { throw Error('Unexpected request'); };
  assert.equal((await handle(request({ description, profile: {} }), env, never)).status, 400);
  assert.equal((await handle(request(), {}, never)).status, 503);
  assert.equal((await handle(request(), env, () => new Response(null, {status: 401}))).status, 401);
  const deny = url => Response.json(url.endsWith('/user') ? {id: 'admin?'} : false);
  assert.equal((await handle(request(), env, deny)).status, 403);
});

test('send only brief with strict format, return draft only on completed output', async () => {
  const draft = {roles: [], review: true};
  let status = 'completed';
  const send = async (url, options) => {
    if (url.endsWith('/user')) return Response.json({id: 'admin'});
    if (url.endsWith('/current_user_is_admin')) return Response.json(true);
    const body = JSON.parse(options.body);
    assert.equal(body.input, description);
    assert.equal(body.store, false);
    assert.equal(body.text.format.strict, true);
    assert.equal(options.headers.authorization, 'Bearer dummy');
    assert.ok(!options.body.includes('fake-session'));
    return Response.json({status, output: [{type: 'message', content: [
      {type: 'output_text', text: JSON.stringify(draft)},
    ]}]});
  };
  assert.deepEqual(await (await handle(request(), env, send)).json(), draft);
  status = 'incomplete';
  assert.equal((await handle(request(), env, send)).status, 502);
});
