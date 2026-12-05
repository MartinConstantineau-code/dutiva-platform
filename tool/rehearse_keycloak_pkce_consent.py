#!/usr/bin/env python3
"""Synthetic browser-like PKCE/consent rehearsal for local Keycloak."""
import base64, hashlib, json, secrets, time, uuid
from urllib.parse import parse_qs, urlparse
import requests
from rehearse_keycloak_pairwise import BASE, admin_token, create_user, request

def b64(b): return base64.urlsafe_b64encode(b).rstrip(b'=').decode()
def allow_http_cookies(session):
    for cookie in session.cookies: cookie.secure=False

def auth_code_flow(realm, client, redirect, user='synthetic-member'):
    s=requests.Session(); verifier=b64(secrets.token_bytes(32)); challenge=b64(hashlib.sha256(verifier.encode()).digest())
    params={'response_type':'code','client_id':client,'redirect_uri':redirect,'scope':'openid','state':secrets.token_urlsafe(8),'nonce':secrets.token_urlsafe(8),'code_challenge':challenge,'code_challenge_method':'S256'}
    r=s.get(f'{BASE}/realms/{realm}/protocol/openid-connect/auth',params=params,allow_redirects=False,timeout=20)
    code=None
    for _ in range(8):
        allow_http_cookies(s)
        if r.status_code in (301,302,303):
            loc=r.headers.get('location','')
            if loc.startswith(redirect):
                code=parse_qs(urlparse(loc).query).get('code',[None])[0]; break
            if loc.startswith('/'): loc=BASE+loc
            r=s.get(loc,allow_redirects=False,timeout=20); continue
        html=r.text
        if 'action="' not in html: break
        action=html.split('action="',1)[1].split('"',1)[0].replace('&amp;','&')
        if action.startswith('/'): action=BASE+action
        data={'accept':'yes'} if 'name="username"' not in html else {'username':user,'password':'synthetic-password','credentialId':''}
        r=s.post(action,data=data,allow_redirects=False,timeout=20)
    if not code: raise RuntimeError('no authorization code; final status '+str(r.status_code)+' location '+r.headers.get('location',''))
    return request('POST',f'{BASE}/realms/{realm}/protocol/openid-connect/token',form={'client_id':client,'grant_type':'authorization_code','code':code,'redirect_uri':redirect,'code_verifier':verifier})

def main():
    admin=admin_token(); realm='dutiva-pkce-'+uuid.uuid4().hex[:8]
    request('POST',BASE+'/admin/realms',token=admin,json_body={'realm':realm,'enabled':True})
    user=create_user(admin,realm,'synthetic-member'); client='product-a-pkce'; redirect='https://a.example.invalid/callback'
    request('POST',f'{BASE}/admin/realms/{realm}/clients',token=admin,json_body={'clientId':client,'enabled':True,'protocol':'openid-connect','publicClient':True,'standardFlowEnabled':True,'directAccessGrantsEnabled':False,'consentRequired':True,'redirectUris':[redirect],'webOrigins':[]})
    first=auth_code_flow(realm,client,redirect)
    consents=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    detail='{} consent records after PKCE'.format(len(consents))
    revoked=False; revoke_detail='no consent record to revoke'
    if consents:
        cu=consents[0].get('clientId') or consents[0].get('client_id') or consents[0].get('client')
        try:
            request('DELETE',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents/{cu}",token=admin)
            revoked=True; revoke_detail='consent revoked through admin API'
        except Exception as e: revoke_detail='revocation failed: '+str(e)[:100]
    after=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    second=auth_code_flow(realm,client,redirect)
    second_consents=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    checks=[
      {'name':'browser-like PKCE sign-in issues tokens','ok':bool(first.get('id_token')),'detail':'authorization code + PKCE'},
      {'name':'PKCE consent creates a manageable provider link record','ok':bool(consents),'detail':detail},
      {'name':'provider consent/link can be revoked','ok':revoked and not after,'detail':revoke_detail},
      {'name':'sign-in can recur after revocation only through a fresh flow','ok':bool(second.get('id_token')) and len(second_consents)==1,'detail':'fresh consent record created only by a fresh flow'},
    ]
    out={'started':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'realm':realm,'synthetic_only':True,'checks':checks}
    path='/tmp/keycloak-pkce-consent-rehearsal.json'; open(path,'w').write(json.dumps(out,indent=2)+'\n')
    for x in checks: print(('PASS' if x['ok'] else 'FAIL')+' '+x['name']+' — '+x['detail'])
    print('Rehearsal result written to '+path)
    return any(not x['ok'] for x in checks)
if __name__=='__main__': raise SystemExit(main())
