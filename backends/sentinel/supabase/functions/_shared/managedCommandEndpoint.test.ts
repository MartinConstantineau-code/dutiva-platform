import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedCommandHandler,
  handleManagedCommand,
  type ManagedCommandDeps,
  minuteLimiter,
} from './managedCommandEndpoint.ts'

const org = '00000000-0000-0000-0000-000000000001'
const plan = '00000000-0000-0000-0000-000000000007'
const command = '00000000-0000-0000-0000-000000000101'
const payloadText = '{"fixture":"firewall-policy-A"}'
const payloadHex = Array.from(new TextEncoder().encode(payloadText))
  .map((byte) => byte.toString(16).padStart(2, '0')).join('')
const envelope = Object.freeze({
  key_id: 'fixture-key',
  command_id: command,
  tenant_id: org,
  asset_id: '00000000-0000-0000-0000-000000000002',
  enrollment_id: '00000000-0000-0000-0000-000000000003',
  actor_id: '00000000-0000-0000-0000-000000000004',
  grant_id: '00000000-0000-0000-0000-000000000005',
  approval_id: '00000000-0000-0000-0000-000000000006',
  capability: 'host_firewall',
  policy_version: '1',
  parameters_sha256: '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
  issued_at: '1000',
  expires_at: '1300',
})
const publicKey =
  'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531'
const fingerprint = 'b0e05eb5c13100b301ac4555efc315e08506ea9058fd576b3ef2495638fac501'
const signature =
  '50b0f3ed84159fda9cffcaa085df07741964b40456215f9bab37b0f67add564e3e9f748096d4aa6227ad21eae6187481b5afac408ddf34493f824ac4caa8c50bd73bb4c1437fd75177f36f39f2e3d1d09c8029b6dff04fae5d7ed10fb00f280ba87888ce585ccc1c315a391cc74e1bc4110748d07815ed891da0d8b679a8aa72d90beb5b4144640a888fba142e0d3a63390895f8c2d65b01d7afb89e43b4df5baf41851ce73b2b5e4fd406d84c08b4d1dfa15a472e09294f02f02e9b30f534683d9d704ab6df4b86ba6265ea2875b93d70146919971575a07705e0b20611d50a2e018e57b0027040f14ffca1be6534930f25886c001e25ab05cae820c260c624a9cf5fdf207aaff6a681fb41389ea73f3947ea8490661b1e8c2cc9a5c2116b77a1f8b21cc06f443d583b9132a005cfb7aad63ad8887f02e587be7df229e1078076fa09a4181adec2249eeebb8d2ca6b59243bfceb8ae56dac28b90cbe8b3c6d2d5e8d8e2a8a45d3e88ac0bda543816951832fab54424901002ac12557120411127c201a53e3992da384a96238491193defa86049a2187f31f78c4fbb53037c4636bd66e3403f50638b3b4e47ede9d55d6d66b5d2ea66973d37344ef395b12c4de20aac0e2d3bf1eae93a28b0803290694e7644a5937c140a3033cf3a3da888f028f571f9c0edc48b747a1957f5d33bd56aefc3833911bee9233c0a67c23c10fafe9c9319b8e46986efb6b54acfd2b21d4d5bda90ca98899d2aff09bd7ad5e37aaebc3ceb10b8fd33b4cdd63cd884e9e914383ad017796b0f3dbf8029b2fe5c4bfeef6f3deb82313c019311efa06bef913d135ae045f0ecda9a827b737b6c20e30e483db9e2fcc6fbdde1705e70c1fee5385a7da74a43f5f9203d9df024c25ee581d16f63f659548e6cd8ee12122026ea6c4f630070453e93b0cab8e2c777ba94ae14f38c00ee7a76fda07ebf6f5868683437e64898d63b0090af852a12347bbce354bb3ab645bbebef0f0b1ea7c95d8061685020e0fec082651761539ada2432f58f28789f66d481c813772b891ddaa0e122cac2d2d8ced05e760170fa39928e71535f0630fd7bc0101ad2bc2e1d785cfa22173b0f9a23afdff393de873c72c7eacdf4a6541c27add49806730d60cb5c7af1d55a6495aab90904f330d8a32067d97d5bf67434305af41485b5a9b62ffceb6a747aff49b1eb45f9d60ef8ced67fb3dfd762a83e729b0551ca7765584e834a1c6d4e5ecfc1022e8b366f39e2a2857042d0ac13106604fccc1083b0306e20503cf5dc70566e5b28c74c02f129dca20701b810ab9fa455038883f389c282c243cc17c6397a64165f06600cd1f0909de4560db4d4e58c3d74a245f7a80d8488d5da9f2c9b407299bbadf2a9e3f4e1578b835d301cca93f6b1f17c5d83a97a4eb8c30aee11df22c03dc05b38d33f87865fb84d3de0a9033d490271dfdc4ee30646087d223950fddc18b0ca457946a111cef87f20d4cce6fa6a853a03e9bd55a8edfa33d379c345a8e0093c6700225e6092e7d25431f0a182f38b63becd1cba8c71104cd01cf86b8dd80f1fe1a68ad527c3fc8f847b25868523cbb35d0fc3d16ede12c1d64047bd5977e8962675e905d3baa2c402ee6625b3f43c0dd9098379485fabe6152f2347c1877a4336cc4feda632cf45fcd69b8658793ab921f077d75abc223ddb6d07399ad0fd01bd285e3521bc4bb31e0347c8ea0c46f152a129097a4fd4cc24ded20d9578f28244988720f11a9737add89abf7c077f2e8414063ea40088ed1c610b97c504ebc242f170862d355a0c70afecd3f59a5596646449deaba7835e3fb5cb2a5b941c9c950f823aa6ea851c00ec404bcd4793736a193d3cde20a064114313768e37d842a20f7d7dafdbea2c3ecbf8c0a8e97623de3f48ad64ae031e9e62f1182f75999913228f4c3e29944129b6fa580499a16c461c8e887ba9078ae44dc69656a514a236fd8ce2985e283f03fabfdf817aaa64b19d1fa37bbba821d9af0bc0443e16609b34201a0dbd6855083a236e7f7e215d67e0440b1bb1283b0df8c63c9f6c42f5fa59f72b79d730b763ee80afa7c181a9888864d0b771c61a2898edc79008b3355fd4c5b4fd82772ad9fc3e48a4ef641dbafa2ced6fa2b883f6ad6249f2defe5016117ddacc1e306cf6bc97a38fa2dee58be0ddefc0ccae29149414c887160aa42f9fb8cb8f6e13dda495989056699b337715b60418a544c651b2fd81d27e07dbf7475a624e889b1d4b490b954fc536021376965ea604456be06cdb1f063aede53518d7a6cbeddc45bad19506f44e22d276442e6e0553854ad9b8f8b3cbab742da7a9311926679a7b8bf76a26fddf0645b90a9a65d27857119b1ff8c5d2353d30e2460b34ad2dfb2d6d2a9e334e376b6e1c6c6a861a818c312bc67ebdab1896e7e97a5a2f49ddd19a79c5c8b9bbca7df0104fad335a01c4a95d907d3de15342daa12c2a8444595874a9d139acb2da9232b42b3a8bbeac2dc67650e95d88f599772eeb3078137c0c8622c4435e9d03329ceabc2c028d5b55d2b295752b95ad609d17365ce4bc0d10c27526951db9031b16d48fc6cbbd0722ca8171504fd320de312311e8813435aa3ee03fe9643497a3b667013044c4454e138f1ea4faadc01fc8401daa0adae09f64f8f0be2ca1aba6e9f52dc2529483e18dff4d4e141ee502efa9a65390e7c27cf4aab946a9a84fe685a746b6452090bb661b251be9932da8be4a0b134e0d851a4e47e19ddae419bfa4ceb1245a826a83d8d2c30f786d284220c1e946830146b85f9e9b4f51c944f114105a50820944722f9c7cab01df852394e494edaa7549b1222f6e63031ccc0ad7793aa841331fa29248997a0de6af22c6f88cb553a83b9cf74fdde9168a0190354da312e9b9d2cb8d03ef6deb6ae993d04c487ddda370c65b983a2602c3e5e2dcb91d9470ae02b463c30ea4c763a2b6814b02f27904f1b601c2aee9dfe912cc28817c9e1d741b914d5c0bac0e7f1fbbdc112e1e21bae8c6e0d52266e81c44b8a967d5d6fd33876cf5c28600bbe654ef12bbc895f0e3515a7888b01a745deb69b92c549a1ec99f7e71bbe9229eea9d585b59555c6a194a57b97f00161d85fc660ee2e8a7491ca1c6be7a3673e26e1e14a8a1ce14875a536d42f4278436673925286a7fbbc294dafe202be797c07b16e07280a4ca17abd65eff4e380aa739e8480e3ed41c8f03cb2d407a9b34bda6f45d94bf30fc98a4fdaa755f24f01337642f5123cb9bbb5f9c482cbfc1f6b5261d9c6b0205d487cb5b2007a9b254a54995237e141215a980622ee039b4fef29d893679daca6acacb88d921e3ffaf5a04279d8f0e7b085c5b9d5147c207a1a0a20c015f2a9e72257c9c8184c0d11fd3f33657c4076b7b921d8b58708b6f60126ab282bca3d5d0bfe40d30d27c5bc0d834d6305a87fe79a9aae5945aa2d29fb8565e98fcdcbac3c037dd18fc0da2af5e68c5892367544c0f8fb4abd1936bff11da99a4504a2798466165065eb583fcd618d6fef6f5897430c16f409edc5bb4611ef314d41c231cb1f9b82e6cc629a2408970c2aa2697238598bd437a449769e1d4736f89b295961e858fb4cd2896bb2604a71882162a4c70ec56a1d8c318d7fe4781506265d90b54744a6a77e90d8f06d01074184535f71ec8c7a8109d18326bc1a73eb9d87cc77303df12403f4e108ad9431ff56196502ba550c2ae4dc3d6305fd9cedc5aed89f5f1dceb2ca0179a9232e0385f29957ac9ba285f1298ebf57a10bcbfaff5568a58cf7272421f6bd91df534d2c99bf0a1ba9ea1a9f6f29c186e5813f75c911045be0fc8a91884977ac17d3abdb55665f1373141c16ff3b3c4104953f403b46e5c655014e5a0448593c4491da678db9adb53cf613f50dc105c4a0738f3ddb917fa1284f8a58297794a4eea156447f6b4420962d79f1da5b9e5ea9e7f96877d651f1e3c95dfcf0dfec0566a3fb3d40e459b8b98c73f9570c24a3910b5f472e19c55bd7ceab7d9c0e86c4e25c5779f6e799116abdcaf2f769c9a0f547498fadfd6aadaae373a1b0d806b34059cf0e276788b28b7b08e584dec61705582521e28bd40418cfec0df6d974ce924870065b105fd98a9565784c38ff43a1bcb2e33c60e8d6ee21108ed03c37e9a06e705476db7995656cec8ab030f1bdbb806abe75beba54381a6f8c373e8cf43116b952cb91818829ce1e41ee89d20f4b9cf6dc7dad091c4548b379f6c7aa35f9cf1b8c790108c8f4e9fdd3adc8d39386327899f600ebe488c227e48b027e40356dbf25d8cffacf0bbb923e39c59a955beda5326a6f44f0e0d0211480bc059cf25b8d2c1328052ae2e0ba4f61c06819ac50a2b67c3b2c3f5b31cc7378606562762ca47efc46f86625314981012fce900e58384bad42ccff9883b0279d9cb28b8ee71d15cd537cf063e0915c38e90c5e55d807b5ca7c77732645caa3849646f8cd18318af333e2ef11fef5409124e41843b00042302ff7cefdca4e2a2f0936c784a0fde359b41aa6cfabc31b83fc58c9bcf1142bf4f279fc7128d05fc245dbe4fdbbf81d31cd348afb26d595df86fc7d3e630f5d525167e2969efdb1c859aad883432558a4d18c62b2fb59956c8f97a6966134afe953ecbaf1c501cbd53c38ce63a9d787ef7882c74632db5d7e922243a4446495055ee276b88abacba1970a5fb1a1f286491a7c3d749508692b0b5e7f600000000000000000000000000000000040d13171f27'
const digest = '7ac29873d9295c81f63cacceb4bd60e4aa2b53547e7ab75d35340cb302dc697d'

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown, secret = 'internal-secret'): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-sentinel-command-secret': secret,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function commandBody(changes: Record<string, unknown> = {}) {
  return {
    plan_id: plan,
    envelope,
    parameters_hex: payloadHex,
    signature_hex: signature,
    ...changes,
  }
}

function fixture(options: {
  signerRows?: unknown
  admission?: unknown
  signerStatus?: number
  admissionStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_command_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_signer_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.signerRows ?? [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
          ),
          {
            status: options.signerStatus ?? 200,
          },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_admit_command')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.admission === undefined ? command : options.admission),
          {
            status: options.admissionStatus ?? 200,
          },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedCommandDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_COMMAND_VERIFIER_JWT: 'verifier-jwt',
        SENTINEL_COMMAND_SECRET: 'internal-secret',
        SENTINEL_COMMAND_SECRET_PREVIOUS: 'previous-secret',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}, secret?: string) {
  const f = fixture(options)
  const res = await handleManagedCommand(request(body, secret), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed command admission endpoint', () => {
  it('verifies and admits through the narrow verifier role with exact server authority', async () => {
    const { res, calls } = await handle(commandBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'admitted', command_id: command })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_signer_key',
      'sentinel_managed_admit_command',
    ])
    expect(calls[0].args).toEqual({ p_org: org, p_key_id: 'fixture-key' })
    expect(calls[1].args).toEqual({
      p_org: org,
      p_plan: plan,
      p_command: command,
      p_asset: envelope.asset_id,
      p_enrollment: envelope.enrollment_id,
      p_actor: envelope.actor_id,
      p_grant: envelope.grant_id,
      p_approval: envelope.approval_id,
      p_capability: 'host_firewall',
      p_policy_version: 1,
      p_parameters_digest: envelope.parameters_sha256,
      p_signer_key_id: 'fixture-key',
      p_nonce: digest,
      p_command_digest: digest,
      p_signature_hex: signature,
      p_signer_key_fingerprint: fingerprint,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses a wrong or missing internal caller secret before any database call', async () => {
    for (const secret of ['wrong', '']) {
      const { res, calls } = await handle(commandBody(), {}, secret)
      expect(res.status).toBe(403)
      expect(calls).toEqual([])
    }
  })

  it('accepts the previous internal caller secret during a rotation overlap', async () => {
    const { res, calls } = await handle(commandBody(), {}, 'previous-secret')
    expect(res.status).toBe(200)
    expect(calls.length).toBeGreaterThan(0)
  })

  it('fails closed for plaintext non-loopback verifier transport before any database call', async () => {
    const f = fixture()
    const deps: ManagedCommandDeps = {
      ...f.deps,
      env: (name) =>
        ({
          SUPABASE_URL: 'http://db.example.com',
          SENTINEL_COMMAND_VERIFIER_JWT: 'verifier-jwt',
          SENTINEL_COMMAND_SECRET: 'internal-secret',
        })[name],
    }
    const res = await handleManagedCommand(request(commandBody()), deps, minuteLimiter(10))
    expect(res.status).toBe(500)
    expect(await res.json()).toEqual({ error: 'server_misconfigured' })
    expect(f.calls).toEqual([])
  })

  it('refuses malformed schema, uppercase UUIDs, extras and oversized parameters', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...commandBody(), extra: true }),
      JSON.stringify(commandBody({ plan_id: 'A0000000-0000-0000-0000-000000000007' })),
      JSON.stringify(commandBody({
        envelope: { ...envelope, command_id: 'A0000000-0000-0000-0000-000000000101' },
      })),
      JSON.stringify(commandBody({ envelope: { ...envelope, extra: 'field' } })),
      JSON.stringify(commandBody({ signature_hex: 'zz' })),
      JSON.stringify(commandBody({ parameters_hex: 'aa'.repeat(32 * 1024 + 1) })),
      JSON.stringify(commandBody({ parameters_hex: 'abc' })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect([400, 422], `status ${res.status} for ${body.slice(0, 80)}`).toContain(res.status)
      expect(calls).toEqual([])
    }
  })

  it('verifies the payload and signature before admission', async () => {
    const alteredPayload = commandBody({ parameters_hex: `00${payloadHex.slice(2)}` })
    const alteredSignature = commandBody({ signature_hex: `0${signature.slice(1)}` })
    for (const body of [alteredPayload, alteredSignature]) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('does not admit for an unknown signer or SQL refusal', async () => {
    for (const options of [{ signerRows: [] }, { admission: null }]) {
      const { res, calls } = await handle(commandBody(), options)
      expect(res.status).toBe(422)
      expect(calls.length).toBe(options.signerRows ? 1 : 2)
    }
  })

  it('fails closed on verifier/database unavailability or malformed success', async () => {
    for (
      const options of [
        { signerStatus: 500 },
        { signerRows: {} },
        { signerRows: [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }] },
        { admissionStatus: 500 },
        { admission: true },
        { admission: '00000000-0000-0000-0000-000000000999' },
      ]
    ) {
      const { res } = await handle(commandBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed command ceiling before signer lookup', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedCommandDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedCommandHandler(deps)(request(commandBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_command_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed command ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedCommandDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_COMMAND_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedCommandHandler(deps)(request(commandBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local authenticated-request ceiling', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedCommand(request(commandBody()), f.deps, allow)
    const second = await handleManagedCommand(request(commandBody()), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
