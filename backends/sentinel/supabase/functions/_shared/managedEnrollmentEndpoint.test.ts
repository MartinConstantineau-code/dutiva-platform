import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import { handleManagedEnrollment, type ManagedEnrollmentDeps } from './managedEnrollmentEndpoint.ts'
import { minuteLimiter, rpcMinuteLimiter } from './managedVerifierTransport.ts'

const organization = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const invitation = '00000000-0000-0000-0000-000000000003'
const enrollment = '00000000-0000-0000-0000-000000000004'
const enrolledThrough = '1970-01-16T11:00:00+00:00'
const token = 'a'.repeat(64)
const tokenDigest = 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb'
const publicKeyHex =
  '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d93cc29bfe3d20ee757208474ae627c6558d3f6428c902963893098f4dd7be4989fd845238ab37b5f06ec71b56970868012a8254a9723baaa5cf32a8bb9c56d28daf1097b8a4b82346b4cfc21904b497d0421fdc81a3e381b51845e5d3a002e8df9bb4b16112cd2bd7052866af3c57ecb101864eda4b6a19ede19e635274a04c52238e90e4e847bd36ef9d8a2a25883185fbe21e1ea97fd268778d69e6eaa0e3a1c910c9d280ff452b49b6514fd8cfe8fd39fc8bde630d7fd0ee1baea6f54602743fae3681da5cd6fbe9255049f475ca910946c379f69ae894bab8b93603b7382f96ddbfd291c77eb581edc0dc0d1bdd4c75449c523e8b4ba2269835c161edd827f733ade20428ad334546dfa8e40d41c8437e30a6a1e00e229330b9e5d17f41b37fb362f7ee15b4c4786bd9abb77431d33856da38746bc9379b1aa0251ba6616034175af9cf564bace07938f8f98fa9d69f38da6767450ceee84ad48de572b9b3e61806a1bf6f5a02d0234d02593301cb4e818194480a767206994b4984f1e5b23df8867c1aa6fe1d782b7c828675574d36978ab696aadd78947e3446e484faf3d97157cd3961358369fe65944223ba96daf467ba6237951576cfce3ef0846426f099a27effc5542096bd7c5320fc3ffc4346d39ba09e12b4bfb2ba5e145892bc5e8dd5519841c41933245f1930c1bd2a2bcc0687f4d6138f49d345b897efc71062032330cf5aaa9e97e891f1ef9b84f4813b53206c42ee34211582621bfe7b4255e54898cf680e14212696d5c0a6d3480cdefa1ad9b125bcc5e1f645bd992c4627e042861c5d7267f79eb0776ce2aa849c2b5e42a4d0f5353fcaea2289d880ee634efc8e1ca1a2d075e77459b909a7042e517cd34c1341d5132b7e90f3b0709f8fca253da219cb2ad4d1b4fa0431c55a24bd0eda3abad7aa4699f326dfc1bdd3eeeaac9a17d5ba46d94a9ab83f1271dd41d0d5c45eef4e30b69bac7d09d4fc729fd6099e85c858fa3f2cdb9d0345c5cb53e73c6ce016e998568e5979f2498d5513ba67c79d146963cd92e6deec8f038402071915b3d8d94af14dd5580f8960965cabeb0d5b86e5c0cdde17e396bffddcd41cc51b7458650117b4e49fa5e76bbaa1abd089bde0626eb44a325c38c15604a43d1019af8783d116092b29d4dbe283621145f8c04f50e6f8fdf507b5bf74405ec2cb19fb8890fc35b58c5e9902f869d613ef58dc7657fc9251d16207c8aea6a26e303631c299323f809cc352573f1218873c7cf0aef1c74edc9dfb574047d11eb6b77594664824b354007be6579eff81bed50194c92c66cbe0bb1001252336f0b5254b0a59ea55cb85fda5b132f126fda4c146e575c21f28ba7c37734a07f27110bdb709c97231491b3bad5f3f73c52569e525e7ec99d14c349170f24c0fbc45c36937062ab7e86e0ad67c9427b8a1482b4defd5b97d09f7b623a492ba4caf3766267059fed9ff25a0847c7acafe502f438a8f7ff3411a393c877849d683c5b1976a1d20b3fcf27f2b5413651443cb5008462b9e65e42a715409a0e46eeac820b5e0057991231fa5f1d11cace2f547117507fbb965bc42e39459e6fdf5b14ff5559c1193d5e5e1cdd88f0bb53d023aeaa030c2d8bb413d3af08c1a3dcdf2aff61e979b11b30f0f55647100c450787b47672f4af34f3952fab67afb1f763d6b72c9c5b5528ea93dbb4214ae63d8d6ac7dc6cc6053cf89a659ae04d918a96b4e25a275b65fdb5dc2f8afcaa1e779a9490ce10b4fa3914bf3870cd7c510c4690e61ef89ce1fa3fba1b703aa8e73cafcb6db59e40b39678a47d781812dc23d603d055da65603177081aefd2c7246886d6b4831f5bcf89b1ecfd207248ff2334f65efb0d143af85843bd5d66d78cd2e38541657e56e21e99b8f54f6edd32a68428863e0f136875b87a8415116a026ccb84768e2405f7e37d200a383b348a695312c9291cd295424cbd7ca08e2d5065778f14ba7d339113c181cfc184885623f76dbfd76b6ba0e1a5590b2c323f51e2c60d40ab758dea7a46b92cc347cbe95eea05300f797053fb2f59cdd60808fb2c96900d03aab5141e00e5325defbac82861734c51f572facaf9aa57bcb18073e6e04cae2df11a5b198a7baf0d37d0a69594836a6c785b11363f72bf604c08bd732c241377b257644628148e8b83837b8ffed8989a685fc919080d9a61d4847e81982e3781937ca1ccfea68fc148e127422266d91606f7f71c5227a7f9ca31579d719603385b1a6b9a97ba5b35ba6653a2787a1da5f59d62fe1324c7cb0bd0cc5892bfd41612cf056a448edf374ee64a1761268b98843bce5c2f43270ac3557737400f50bbc373204051b2c00b0931b9cdc32210fd5d548e3c6e52efb166585299d7d8a637e5512a5821eed4561f01cfe29d4b794a1525374f54ce1f72aa9802725efcf9f5534da3a5d30bce07c231a05cdc6d8afa769e3f5670734f19dba1c0c18dac27ac44a37db431f332896584d90ebcbd883bb7ab0eaa0482a11554d07182bdc46f3cf84f9cb104d81c46fe922f3015738b91f387ac5fcbaa293d7e7b45e530a5812de2f9bb54bc335e7e32921c57789bb02bac798d587a30902528e50801bde312ed5a97c7499622b52526dbb83332e1795e5cb70aabaa6b345a59bc2007098f8b3e064f3eff46018ab0b2910d065d05f788f8d26bd025642cf8270ea4fc6ec3fcb648fdadaecb954f573f124aef32baed7477fa7cc1b0d878c20ac49d149dee'
const signatureHex =
  'bf3cd18f30e693643cbc41f679bc1d61eb9b5e538cdd6d6f77c8ce7db408a11f2a8860632a73f1474d22f6f018d76c7329c361cc6d1be29c5ede925e69922d0fb89629e820b9c014481f6954daf2ce40ae56621d7bf7e95e7135045c8888e1c0210cf8bcf15c53121285e8f3ad729721261e5303ab1c40fdf97d7d0065c89a8b491a9d28bfca9688c97c51b5dfb5fc2e224a004016850ee677646f75fc65e6ae2b6213e915b68d241070823f4c5e8f832ce1410f9239e2de520743b510c0d39552893876aad6555beeb4b255dd200dd97e3def44282ecca69c5e2226f40995a89ba59cc3de4edc50f02dedcad16fbbad350365aea451950ad03cb5fdbd8552da9558ffa51ec134a1de1223e91dd5a46f27bc2424fb6c35e31bdd2a954b0d3d6f3cce0c761180982a8532d41523bdf09e128f31cca617255deccb58fb3773abb88fb802f8be4e5ec177156dbb046a088b3682069882a55e4b94c80bea7998b756555f6c4d4c319ccb0d6b1bfc8c735f0f634548b65335d777bfd37faddfa21fad7d1f30475a02a034a2b4cab4c86106934e28a6b8cd46fa6f02e5fef3258e196f932c2a17fcbb96d4b9420e746008e096c466e3c5b85685c3cd54ccc8309873f11eb56e582c99b3cc8776bd8d28696b0d2f3370e759998a9ef94450002480d54cb62ff3dd4eb33383c46e55778b057bd38a4938752ca3d6012ce551879ae4348c1773639b942cee2f8e95a330df4b7fde44e9ba73018aeb6bc272c4a5ca5e9e55ba05d9a1615a6981d8a335c523fd8b20bd697e1168ecc7b3660a7933d1375d465058aef3382dbdf734ccf5fdd53c2aee04c0a356bcafe888ec81b41cbcf2c41b748052f6d5bdf7ddfca6b1a434c39cf66c46203e368d41f916fdb2d56619420e2bf6b45da00c738a4d9acb20ed7c4da512e48a0624223854336b1493d7661fedf6b072ccd90aa94f822086fddecc44184b13b6030710e9fca154cb40087e7852db794551dc2bb97eea76e5df26f64f250327218dd60f1df94f6cf5021c3c72f182a5c1ec853e06eaea038ded675a6a3e22175115ad33f18945b6e9e7b2b276c653b7345bee40771edf86a3ae938adc73150be21b25057f56a1f58c1da03567f4a0e166564f7af0d6303e027217e3710731831b7672b1478e927f128e4fe411bf88e4ed049ca7c5cce0c1b1c981d8c6d339a56e1202b9817ea41714cb143459cda4d485140029b9bb482458350926746b2c3c066dec18488a51674393947569a056df6c4baa0d417c9d70385d97058a4a46e387c1cf4fbd2b129f7b54f331f1725b71687b9b06b3f19ab2f5fcdbb5452dce4e3b8d7a30b072044951d7454ee80de42980f092e3417b2c7ef6ec9b5a16c4402c10d28afa9720079c1c13a2f58488336908a2f38c18516425dbb61ea7c3bfe986bd2208ef718f0d8cf4876b7daa0f65b70123ff62fd93980aa1a8271f437087deec545c0f0d6cc939616af2cf914f915937f9a173c1aebfed08d537d881ed4e78f0ff099dc0bfd0f2dd21bfe4a3ef635b46195e078aa32d35d0f9295102b88965f26cac7dde331ebe4978fefc2037215ae6bf495fec608d342c52b26c825afab4f61f988eb5feebc0044b74b4762e1128e8c261bf36bbc312cc99418334a8097ed298b27386d4156621bcfe0b756ee318676cfd71febf37b1079836859661e628914add45da4b963cc9dababaa1c44a730dffe94fbef4e36edf10edcd62a2fda66c1ddbe7b44fc920f22d78e83db456005d19b26f228a35b6b2fe88a41abe898ad29ea9a567ed211c03400824fd4490aaedcee3d8fb4acb7bfcc7331bdd08b95a8d6b8032ede22b20c5b60f9312a7ee4bba445eb1737ecc9d16fd5e37eb0acea1828eb05ce426b3730f93208cb89a9144a8105a9540ebde0e40be6499135cbafcf62f110678181ceaa1b9ad2163d8f10cee0d878be1ab30fb590aa8b02fa71c3a8060f85c1c3990d3d692ffd1e673e1e5174c65f4bc0802771b2d3ea20096e42aa6348fe133d9ea46da25606ac30f5c06ec952239074e93f298aaf867a01776fe652da8bbeb0625591f9ebf0790d1c21bb28a029a1d0c814dbe5113c44a6955d6956cef5d43854d10b00b82055512c83358514f8c4eb0758fd8c5ecf1f75e17cc1c1f743d44e5d85f598c61790db34d2a8454800d7d8243462cba00e98388c0d3a060602906b7effe5f3eef386fd822e020f18936d537c4fc8fc8d7b7b4380ac5a0c7306ded18ea396336275aec15325a198f973e8fafd8f280e342d64e4df120008b075c71ef6d6663dd18553d657de2e80e83e24d378a4f8ec21b94dda8c73be8ff43c775848d01685fdfe9f178b6965530a4dba10d49708deb70cca8d566fe357e92294caa46aac690cf736412bedb104a463a1de795fa73c3216a36ec8269b2d260d7100a9e839f7b455c75629c5f42c8dcb91818cded31de678b43c5461294ae3972ffa3fa3c8fbbb0256ae3e55f211bbd4e4741835782c9e10933b6966e6852c66314db1e8376514052a823c73abc9944a489d6cba699f5f1954d286136ffe6c19d642aa1a98083b747bf2b4408bba8776e6c15a38c0d144d9a623f040f444af15acf13d35142794aeb13a68869338a7e4586cb59aa39760741cb610fd37402ab8a5511fa33b8c7ce04684efd9a3cd6f0dc0c0147af0a9315527d8f2d127aaa27881fc1808dbe865b772e1fef9b338e366b74e6692b7a9b2ea164b09019ffc6a4ffb7c5840b0d3c1801afbefa09bb513d13a58ac3785449838a5bcb9d1038c0722746e17aac879eea645034b30db87bb624803e15407bda0d569cf7dd4dfa22fecb98fb78579342c27c2270d99f42467d6210d22f966792f8227e1ba9d2b722b01782c97aa08c486930147d79be6497feb8a4bbf49e7d11498888d286d5bd471b1e4d9ff48dd4c3b53ab69fd2c86c4507850d1b7523170a0fc7a2c13c4acf2a79be4a15fcccd1c6ed825cb626316ef2e27cbd029563b29a02ea6ce245088429836076853ffa556beffcd269952826eccfc83c34c809f00b0ecc683ea135b09198f3998143d612907bab7039cfa9ccb73289452a63dd6153a6bb0c6500b5d8902eabe813f8bf4b389d132fa591133cd2ef4e3bf04ba7aa0ae74f7f4c135e0cf3edae6021b30989b6d406392eef662f7382513b285d784addcc515d4ae4c6a11ba3a12f81f47d7fb994d8f17c2c67592b2ce22f8c492bed27184963a757d8741b9c66706b2327e5af388dc5cb181731464bc6fa3638bc00967ab9a816e3723ac5dbb09a23ff93ea300d98331ac832a67dd07417dfcf8fe01090f309c1bb0b78bf3273806964fc0d0852fbbb2951a411ead29fec17354de855475432a99d6b6fd33787f44eed036fe73a24a1ab3f4450b6c1c5fa867158d593fdff0c0c2173df39ab1c181dda3652bfe0ba1d2dd577149962fe87eeb6237a6547456ed53b27aacfa2937d36f9e00cd10e5fd15baec7f3cf0722e2e2c76035bb212036f8885ce1252283ae386f63941fee54c3999af8abb4b00617d1c18424a741ed437fcf30eaa2ddb0f77b130e5ccb8dd019bd0c7c6b9c2ad7b8b5914d359587b8dac42eb726746c55121353b791150b2b59736228b5fb2b2dd60bb31cb5a2878832b12568f8d727213a072e4eeb88ec0e9c345eab0bfa3c3eb6eda74b10dce4eb4a2ff7321de74cffcdc0f32c072500bb73dc3263b142bd2a60200eb8d0b519ff931ea7e7151431a2d064f765ccc80f1954cd20438144bbb01d6a938b091c5c738d91abdc5fd9ad0eec0366b342262436379600d2a97dbed0c12ffaf23edb12b3c6aa740ed7361c6dade5873fd56f5c07918f139573b4b48df96f13d97d9b1c3e78fad175d2121d31e1a7ada85eacc459b5e2bf5bcd02d92faca1573f8b8f6c6210943f4ae5d19d9afa177f9786b176f69129fd5a1368e072b61c248c53750282a73eb485eac0634d7c6f3903e916aedba8f5788a2e64fb352bce4f356fdac75df4451d7d180585565dbd2c61af504275ddf58f728fd1c3aea75425d8de4076f8bbe24f6f882379197a589535867ebda9cf16e5dd44061499aa068ec63d60d7ec82231e6831905123239667f0bd3f5ed28a2b385a38dcf4a91ed2be37ed4a43b23e266446c52ac2de5b28da1cb00f0338296b796bfa7f8a61e5e6d643bf0a798c87f5e3646c96c2692ed88069c920ff45e080d1efdcdaf62d4815d66dd619b94a1d49c4bbac00b2e9a7c13aae976e9e68143bf6e5cc66f467d48d042b776bbfe3859293c9c28b2c9304761bd5c2daf975c3a9f5f0b529f3afcb2742335b179e595f715bc2b3e2b2a6fa9fe7a1c3fbeb5cceff24c8e8b8affe3cffe35cce525b229e4a14849f5695451366d23132dcad23404f40fec53b40db325661a5270319fbfa59378c0141c6b0ee5240629e17b76cddd0e75f7cb8238158d2d8a0183082eeeb89a860359a99a459563624ad22fd92cfcc231183041510365acfd4d24c7d4b75664bbf4d73f8a0f19a2830d6c91f3a9b7a340e8a214ca50a0afd1bbfe2692de22a442cacd5a82e567e8d66ddba30dce77d205e46f4c378ff42ca896ab2aacd171879375c0fd3fb8a190078638da64c9cd55cfd397902d88f178f2cb9591f33dbcb87bed57ed26930a519caedd616da702e3504a181350e1bc4cbd2acacd4da2e0457c2defb6f738aaee33083d0e3ed2d5b5f87d8e3383d5f6c82a2e731425b5f70910000000000000000000000000000000000000000000004090e141b21'

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function enrollmentBody(changes: Record<string, unknown> = {}) {
  return {
    organization,
    asset,
    invitation,
    token,
    publicKeyHex,
    signatureHex,
    ...changes,
  }
}

function fixture(options: {
  consumed?: unknown
  consumeStatus?: number
  expiry?: unknown
  expiryStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_managed_consume_invite')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.consumed === undefined ? enrollment : options.consumed),
          { status: options.consumeStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_enrollment_expiry')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.expiry === undefined ? enrolledThrough : options.expiry),
          { status: options.expiryStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_ENROLLMENT_VERIFIER_JWT: 'enrollment-verifier-jwt',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}) {
  const f = fixture(options)
  const res = await handleManagedEnrollment(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed enrollment verification endpoint', () => {
  it('verifies the V2 proof and consumes through the dedicated verifier role', async () => {
    const { res, calls } = await handle(enrollmentBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'enrolled',
      enrollment_id: enrollment,
      enrolled_through: enrolledThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_consume_invite',
      'sentinel_managed_enrollment_expiry',
    ])
    expect(calls[0].args).toEqual({
      p_org: organization,
      p_asset: asset,
      p_invitation: invitation,
      p_token_digest: tokenDigest,
      p_public_key_hex: publicKeyHex,
    })
    expect(calls[1].args).toEqual({
      p_org: organization,
      p_asset: asset,
      p_enrollment: enrollment,
    })
  })

  it('refuses malformed schema, uppercase UUIDs, extras and malformed hex before proof verification', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...enrollmentBody(), extra: true }),
      JSON.stringify(enrollmentBody({ organization: 'A0000000-0000-0000-0000-000000000001' })),
      JSON.stringify(enrollmentBody({ token: 'a'.repeat(63) })),
      JSON.stringify(enrollmentBody({ publicKeyHex: '00' })),
      JSON.stringify(enrollmentBody({ signatureHex: 'zz' })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('verifies scope, token, key and signature before database access', async () => {
    const bodies = [
      enrollmentBody({ asset: '00000000-0000-0000-0000-000000000009' }),
      enrollmentBody({ token: 'b'.repeat(64) }),
      enrollmentBody({
        publicKeyHex:
          'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c37584a6e4279aecee130eea890904536acf4553249923d4f0eba42de40472cce3349845612808d0e506b04e4fe1781b1c2aae0d61666c55401e81c7a97fa96806ffe1b720a40e33a11769b141aa0af327a7c2ba390d14185dd554bbd46f919d43c7586438fd284f7495ae584ee953852ea411facf2a6e1b95619f399dac5117149c8473d700e6905661b76d7918ec0a8db24e91ecd52ab2e75774d555ad3e28e2e946dcf0f45e6312b26d362776f5d55054978c3b241486535451b889ae3a6cb249a23cff2a99b9c1ee40430fb4628a5f2818bf94513c0e11061a2fbc9f4b0a76855b380a765812427657cef12cffb5e1c92e62b2f0ad2b42876e90669b4563ea609ff141cbe8ce9738353812fe2747a72e42eb6da23efa362bddbab852b087dfc2da6f4ee3207b1337ee15ce98942f0f14c176170548203b3786d68b49bed1ff1b7004fe86b35f2569190312d5a96e56a440b1cdf4749a8d72db60fcbb4533bfc08e9edd0414950eb2764c11d5055489aef5a2b9c432a6f71704d9c2d5a4adc8c77cf4bba50f002c7c169b865484c8ab2a96075b2a7e9935a4e4bc018aa7c07066488fd31e50372c1132f46440dc51f2e5f0561a28f5e4ca9a8b5b25c405fd626a7b86e6f4ce5e2b0baad4a83ebe197ea9e0a599dea31af1961adfff5c04ccdc5e917dd647baf5d3d0675d8cb84c74fd42c3a8e9af622b73af6135981220178aa49ed6f7ba7f15e2b469702fadb8cdbf82dc472e505d7ce9a108470815ec6a8ecf5148d7f12cf3ddbebde919fdeebf1836cb82038e5a167a58774ff2dfe4f8091d2b6b69f8620928df11312d45bd9125b8fef54d81c69c438d547b1304a390613b4c59063df93044455555e924843658f6943410359178cf66b886629be697a5fdfad5dd43a0e5f2249590f6063a431c3ef4f5c06f1726e144b041a882165515a82401eeb1cece050c5c211cdd6997d27e452681aab514b5635c3000d7ff2f8ab83f472fa2476be4461f51bef28c48a12dce04e28018885af938cce33e9af7fa77b99708ee7198fe4e0ef0d294828dc51f74a62469d1880967367b56cf470314dea7966ab9fe7fb36424d5642214e85d3e1f18250be8016c91b55fd6e6dc5cb55f67725ea5205945c8f1f833e4de81858a2afbb577aad41ebf74a4586dacd9bf3f85c9117d91a438cf0ff0ea7f94d0aeb960aa89959a661eee6883c3bff9eebc6df57ce0d5c8dd10c568c4149568768b3782bd05612146f850e2dbe7e67e5d1f1df19f2e61f3524422a587ae1f0515e8c54cf388c9bd005ac870600b547e6c58d2b8188da9424fc265883df0ff6a1440067b5e9dd7e7de3aff619a17091b40496661c70d2182a2e18bd665da0098594a91874c1fee87813db053faa183283aa1cdf32b0bd6c89b031810bc7a6e58ac9bcd607d24583e9ff9938a85b866d30bee6714e68001f5332775443094366b52db5d52791aaaff45697a8ced12c942eaa35d93e5685ad4567c5fb04ab85254d5f08fc3d484870bf8fe8682dcb1162417a892b9f564885aa9e207b8f3d44e48d4be8316bb9436ff0cb1dcfc3ddcee914dd03352d963013bab8235536ab6a72b786e6ca10f41830ae1893607e3b0fac7edcd95c4ca3002429821773f7d1a1468d98eb477d90c8c67cb9826d18d7b1a1a3d77878eacfe983a97ebf0aab885072e1b4c937f384baef44889cb4009fb527eed4b7d1a74c2fe362f97e64f5b8126db8cd3dcff538b3e58b67068858f954f457c8cb48831c2154378f964de777b6dbb4154d524922818ed3308ff607fa9f0300b4735c9014714d00758323af4b1e258a1fd9a52ee5117836bfca2162b0fe3665e252c55a4fddbccc8c0059758a30d6d22d0774fc57d898d321bf7874ff5b949ee3e7e6b1b6704a135baa299602d633ae8dcee4288fe0d48b14d4f0bc2e4579a56bf69ed7d2186d2da52730ef752743c52cd2e801d4c1e029994e23a98250911fc8b3d4a0cc6a9b4522767719c73c69a6189c8865a7a37c00540bc74ca1c5bc6c978fda8eca285858b844f2596cb19d83ea77f064734f6739edeb042516617759544729cc9255115bb70ffee2976824ddeeff8b5397fc91f1d75ad1d5e5d39b2b89e9d6fbce2ce3566960cdaf99107f58a6675fa5fb8ff45c14ec5dd75d4589e430551cc37ad75c034233093f4b08c9d62b271fcc9b1c4b48cac5b83d34d5e40a37a94ed5c79ab0dedf6c7d2cba5126b4d4f1025048160f9dc39919f827906413e9b0f2eb1f7aabe2b38f8cb63e51660bdf1b374a6b77a4a1d6f12801dc37fbcd50d5286cb6ebcbb7322c819757917245475aa930a97e5089f78f5cedef586c866c886fa7feebb53449a78e4789a4c17d938b8a980d3bb8c1021e96a8f28c39ffd73961bc8167b5fc65f746d72b8037ebb48f050cb017c5926a7eca3c73935ab7961b5e3998b2e0e218da9b8db376fabf666f7683b9bfd250fcaa7f3dce3587aa10ffaa641ea7037834256ac897702fb65d589d66e8b9ef53b9f377791a409b23f6dfa925eddb1b9de2b1cca56f9f39f0c308700731dd9d651533d2c07dee1c09637ad646cfa04815b25052156af2a130c9e822b12d93f001369aee447f81cb120b2df5a3af64fbd5b8b942d5758fe4486fddb2ea81ed9b7141bbf9a546c87ce494c537bc330e05e364e2663d9d64bf92da3016a26f6840852376e199759cc3d6cc90369200a18805fb6bfb43336fe64d370c8837b0cb4d53ec03c6cf376257d4c4',
      }),
      enrollmentBody({ signatureHex: `1${signatureHex.slice(1)}` }),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls).toEqual([])
    }
  })

  it('does not enroll on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(enrollmentBody(), { consumed: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { consumeStatus: 500 },
        { consumed: true },
        { expiryStatus: 500 },
        { expiry: null },
        { expiry: true },
        { expiry: 'not-a-time' },
      ]
    ) {
      const { res } = await handle(enrollmentBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('uses the database-backed enrollment ceiling and fails closed without it', async () => {
    const calls: Call[] = []
    const responses = [
      new Response('true', { status: 200 }),
      new Response('false', { status: 200 }),
      new Response('true', { status: 500 }),
      new Response('null', { status: 200 }),
    ]
    const deps: ManagedEnrollmentDeps = {
      env: () => undefined,
      fetch: (input, init) => {
        calls.push({ url: String(input), args: JSON.parse(String(init?.body ?? '{}')) })
        return Promise.resolve(responses.shift() ?? new Response('true', { status: 200 }))
      },
    }
    const allow = rpcMinuteLimiter(
      deps,
      'https://db.example/rest/v1',
      'enrollment-verifier-jwt',
      'sentinel_enrollment_rate_limit',
      2,
    )
    expect(await allow(0)).toBe(true)
    expect(await allow(60)).toBe(false)
    expect(await allow(120)).toBe(false)
    expect(await allow(180)).toBe(false)
    expect(calls).toHaveLength(4)
    expect(calls.every((call) => call.url.endsWith('/rpc/sentinel_enrollment_rate_limit'))).toBe(
      true,
    )
    expect(calls.every((call) => call.args.p_limit === 2)).toBe(true)
  })

  it('applies the instance-local enrollment-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollment(request(enrollmentBody()), f.deps, allow)
    const second = await handleManagedEnrollment(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
