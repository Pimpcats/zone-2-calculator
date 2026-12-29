import {test} from 'node:test';
import assert from 'node:assert/strict';
import { APP, GROUP, VERSION, distribute, listBuilds } from './distribute.mjs';

const uploads = new Set(['14.1','15.1','16.1']);
const build = (number, state = 'READY_FOR_BETA_SUBMISSION', extra = {}) => ({
  number, state, id: 'id-' + number, detailId: 'd-' + number, processing: 'VALID', ...extra
});
function mock(rows, options = {}) {
  const writes = [];
  const api = async (path, method, data) => {
    if (method) {
      writes.push({path, method, data});
      if (path.startsWith('/v1/buildBetaDetails/')) rows.find(b => b.detailId === data.id).notify = true;
      if (path.endsWith('/relationships/betaGroups')) {
        const b = rows.find(b => path.includes('/' + b.id + '/'));
        b.assigned = true;
        if (options.auto) b.state = 'WAITING_FOR_BETA_REVIEW';
      }
      if (path.endsWith('/betaAppReviewSubmissions')) {
        rows.find(b => b.id === data.relationships.build.data.id).state = 'WAITING_FOR_BETA_REVIEW';
      }
      return {};
    }
    if (path.startsWith('/v1/betaGroups/')) {
      return {data:{id: GROUP,attributes:{isInternalGroup:false,publicLinkEnabled:false,...options.group},
        relationships:{app:{data:{id: APP}}}}};
    }
    if (path.endsWith('/betaBuildLocalizations')) return {data:options.notes || []};
    assert.ok(path.startsWith('/v1/builds?'));
    const included = [];
    const items = rows.map(b => {
      const relationship = (type,id,attributes) => {
        included.push({type,id,attributes});
        return {data:{type,id}};
      };
      return {id:b.id,attributes:{version:b.number,processingState:b.processing,buildAudienceType:b.internal?'INTERNAL_ONLY':'APP_STORE_ELIGIBLE'},
        relationships:{
          preReleaseVersion:relationship('preReleaseVersions','v'+b.number,{version:b.version || VERSION,platform:b.platform || 'IOS'}),
          buildBetaDetail:relationship('buildBetaDetails', b.detailId,{externalBuildState:b.state,autoNotifyEnabled:b.notify}),
          betaAppReviewSubmission:relationship('betaAppReviewSubmissions','r'+b.number,{betaReviewState:b.review}),
          betaGroups:{data:b.assigned?[{id:GROUP}]:[]}
        }};
    });
    return {data:items,included};
  };
  return {writes,run:async()=>distribute(api,uploads,await listBuilds(api))};
}

test('private group with a public link cannot receive releases',async()=>{
  const m=mock([build('15.1')],{group:{publicLinkEnabled:true}});
  await assert.rejects(m.run,/private external/);
  assert.equal(m.writes.length,0);
});
test('keeps an earlier individual review and queues all later builds',async()=>{
  const m=mock([build('14.1','WAITING_FOR_BETA_REVIEW'),build('15.1'),build('16.1')]);
  await m.run();
  assert.deepEqual(m.writes.map(w=>w.path),['/v1/betaBuildLocalizations','/v1/buildBetaDetails/d-15.1']);
  assert.equal(m.writes[0].data.relationships.build.data.id,'id-15.1');
});
test('skips unsigned, unlisted, other version, other platform, internal, failed and rejected builds',async()=>{
  const m=mock([build('99.1'),build('14.1'),build('15.1',undefined,{version:'1.2'}),
    build('16.1',undefined,{platform:'TV_OS'}),build('15.1',undefined,{internal:true}),
    build('15.1','BETA_REJECTED'),build('16.1',undefined,{processing:'FAILED'})]);
  await m.run();
  assert.equal(m.writes.length,0);
});
test('on approval assigns original, then submits exactly one pending build and is idempotent',async()=>{
  const m=mock([build('14.1','IN_BETA_TESTING',{notify:true}),build('15.1'),build('16.1')]);
  await m.run();
  assert.deepEqual(m.writes.map(w=>w.path),[
    '/v1/builds/id-14.1/relationships/betaGroups','/v1/betaBuildLocalizations',
    '/v1/buildBetaDetails/d-15.1','/v1/builds/id-15.1/relationships/betaGroups','/v1/betaAppReviewSubmissions']);
  assert.deepEqual(m.writes[3].data,[{type:'betaGroups',id:GROUP}]);
  assert.equal(m.writes[2].data.attributes.autoNotifyEnabled,true);
  assert.equal(m.writes[4].data.relationships.build.data.id,'id-15.1');
  await m.run();
  assert.equal(m.writes.filter(w=>w.path.endsWith('/betaAppReviewSubmissions')).length,1);
  assert.equal(m.writes.filter(w=>w.path.includes('id-15.1/relationships')).length,1);
});
test('preserves notes and does not duplicate automatic review or notifications',async()=>{
  const m=mock([build('15.1',undefined,{notify:true})],{auto:true,notes:[{attributes:{locale:'en-US',whatsNew:'Existing'}}]});
  await m.run();await m.run();
  assert.deepEqual(m.writes.map(w=>w.path),['/v1/builds/id-15.1/relationships/betaGroups']);
});
test('resumes after partial setup without submitting a second build',async()=>{
  const m=mock([build('15.1',undefined,{assigned:true,notify:true}),build('16.1')],{notes:[{id:'en',attributes:{locale:'en-US'}}]});
  await m.run();
  assert.deepEqual(m.writes.map(w=>w.path),['/v1/betaBuildLocalizations/en','/v1/betaAppReviewSubmissions']);
});
