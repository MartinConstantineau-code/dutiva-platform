import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentRenewal,
  enrollmentRenewalIsFresh,
  verifyEnrollmentRenewalSignature,
} from './managedEnrollmentRenewal.ts'
import {
  createManagedEnrollmentRenewalHandler,
  handleManagedEnrollmentRenewal,
  type ManagedEnrollmentRenewalDeps,
} from './managedEnrollmentRenewalEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const renewal = '00000000-0000-0000-0000-000000000301'
const publicKeyHex =
  '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d93cc29bfe3d20ee757208474ae627c6558d3f6428c902963893098f4dd7be4989fd845238ab37b5f06ec71b56970868012a8254a9723baaa5cf32a8bb9c56d28daf1097b8a4b82346b4cfc21904b497d0421fdc81a3e381b51845e5d3a002e8df9bb4b16112cd2bd7052866af3c57ecb101864eda4b6a19ede19e635274a04c52238e90e4e847bd36ef9d8a2a25883185fbe21e1ea97fd268778d69e6eaa0e3a1c910c9d280ff452b49b6514fd8cfe8fd39fc8bde630d7fd0ee1baea6f54602743fae3681da5cd6fbe9255049f475ca910946c379f69ae894bab8b93603b7382f96ddbfd291c77eb581edc0dc0d1bdd4c75449c523e8b4ba2269835c161edd827f733ade20428ad334546dfa8e40d41c8437e30a6a1e00e229330b9e5d17f41b37fb362f7ee15b4c4786bd9abb77431d33856da38746bc9379b1aa0251ba6616034175af9cf564bace07938f8f98fa9d69f38da6767450ceee84ad48de572b9b3e61806a1bf6f5a02d0234d02593301cb4e818194480a767206994b4984f1e5b23df8867c1aa6fe1d782b7c828675574d36978ab696aadd78947e3446e484faf3d97157cd3961358369fe65944223ba96daf467ba6237951576cfce3ef0846426f099a27effc5542096bd7c5320fc3ffc4346d39ba09e12b4bfb2ba5e145892bc5e8dd5519841c41933245f1930c1bd2a2bcc0687f4d6138f49d345b897efc71062032330cf5aaa9e97e891f1ef9b84f4813b53206c42ee34211582621bfe7b4255e54898cf680e14212696d5c0a6d3480cdefa1ad9b125bcc5e1f645bd992c4627e042861c5d7267f79eb0776ce2aa849c2b5e42a4d0f5353fcaea2289d880ee634efc8e1ca1a2d075e77459b909a7042e517cd34c1341d5132b7e90f3b0709f8fca253da219cb2ad4d1b4fa0431c55a24bd0eda3abad7aa4699f326dfc1bdd3eeeaac9a17d5ba46d94a9ab83f1271dd41d0d5c45eef4e30b69bac7d09d4fc729fd6099e85c858fa3f2cdb9d0345c5cb53e73c6ce016e998568e5979f2498d5513ba67c79d146963cd92e6deec8f038402071915b3d8d94af14dd5580f8960965cabeb0d5b86e5c0cdde17e396bffddcd41cc51b7458650117b4e49fa5e76bbaa1abd089bde0626eb44a325c38c15604a43d1019af8783d116092b29d4dbe283621145f8c04f50e6f8fdf507b5bf74405ec2cb19fb8890fc35b58c5e9902f869d613ef58dc7657fc9251d16207c8aea6a26e303631c299323f809cc352573f1218873c7cf0aef1c74edc9dfb574047d11eb6b77594664824b354007be6579eff81bed50194c92c66cbe0bb1001252336f0b5254b0a59ea55cb85fda5b132f126fda4c146e575c21f28ba7c37734a07f27110bdb709c97231491b3bad5f3f73c52569e525e7ec99d14c349170f24c0fbc45c36937062ab7e86e0ad67c9427b8a1482b4defd5b97d09f7b623a492ba4caf3766267059fed9ff25a0847c7acafe502f438a8f7ff3411a393c877849d683c5b1976a1d20b3fcf27f2b5413651443cb5008462b9e65e42a715409a0e46eeac820b5e0057991231fa5f1d11cace2f547117507fbb965bc42e39459e6fdf5b14ff5559c1193d5e5e1cdd88f0bb53d023aeaa030c2d8bb413d3af08c1a3dcdf2aff61e979b11b30f0f55647100c450787b47672f4af34f3952fab67afb1f763d6b72c9c5b5528ea93dbb4214ae63d8d6ac7dc6cc6053cf89a659ae04d918a96b4e25a275b65fdb5dc2f8afcaa1e779a9490ce10b4fa3914bf3870cd7c510c4690e61ef89ce1fa3fba1b703aa8e73cafcb6db59e40b39678a47d781812dc23d603d055da65603177081aefd2c7246886d6b4831f5bcf89b1ecfd207248ff2334f65efb0d143af85843bd5d66d78cd2e38541657e56e21e99b8f54f6edd32a68428863e0f136875b87a8415116a026ccb84768e2405f7e37d200a383b348a695312c9291cd295424cbd7ca08e2d5065778f14ba7d339113c181cfc184885623f76dbfd76b6ba0e1a5590b2c323f51e2c60d40ab758dea7a46b92cc347cbe95eea05300f797053fb2f59cdd60808fb2c96900d03aab5141e00e5325defbac82861734c51f572facaf9aa57bcb18073e6e04cae2df11a5b198a7baf0d37d0a69594836a6c785b11363f72bf604c08bd732c241377b257644628148e8b83837b8ffed8989a685fc919080d9a61d4847e81982e3781937ca1ccfea68fc148e127422266d91606f7f71c5227a7f9ca31579d719603385b1a6b9a97ba5b35ba6653a2787a1da5f59d62fe1324c7cb0bd0cc5892bfd41612cf056a448edf374ee64a1761268b98843bce5c2f43270ac3557737400f50bbc373204051b2c00b0931b9cdc32210fd5d548e3c6e52efb166585299d7d8a637e5512a5821eed4561f01cfe29d4b794a1525374f54ce1f72aa9802725efcf9f5534da3a5d30bce07c231a05cdc6d8afa769e3f5670734f19dba1c0c18dac27ac44a37db431f332896584d90ebcbd883bb7ab0eaa0482a11554d07182bdc46f3cf84f9cb104d81c46fe922f3015738b91f387ac5fcbaa293d7e7b45e530a5812de2f9bb54bc335e7e32921c57789bb02bac798d587a30902528e50801bde312ed5a97c7499622b52526dbb83332e1795e5cb70aabaa6b345a59bc2007098f8b3e064f3eff46018ab0b2910d065d05f788f8d26bd025642cf8270ea4fc6ec3fcb648fdadaecb954f573f124aef32baed7477fa7cc1b0d878c20ac49d149dee'
const keyFingerprint = '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec'
const signatureHex =
  '6f86e43d461c233de864c8a5b7a94a0d90c21945781a0814ce0c14c69f4433b41ad237101c8918715ffc1bc072cea8bb32fb01319cef0706a9d8a8408165a60fe1c75c7b83d5e4b1d77b0d50718789c45067f2a2a75ea00cd9d3716e6f9d80f0ebed2c1e2a2680a5372502b9abea24f25ccfa309cc27a232a2be3115176089ec2f8d0b45500b6baf4a9f4bb426e8ebd621c71f6fb42af10bd89215ed608e3e985e10ce6ca07d35f7ea8aaf2fff36b8cf90de13f67334e57702fc9c223104551ddc653117bae663c9d416d6321dc939667b4c8274d2e91009686efc0a1b422cc5528fe3c7a5e11f04d0a544054843b2756499351e26aa7c456af3caf4a4aabaa616c51a101c7fb1e382920e484f258f81d2a64e5e9277e65afe24e0bfa4c58b04886a78d2b68c434224f0caa58fed0de45df1693244207fa7a01dacc541a2c773d95c60edff2c4842ee358d441cdb8a4b493f73babfd4e4b325b7d414b77116e022c2c8ba2d1d091153a37cef64b9dcaaf153739e8fe821381ea4ed7691fc095f9a538d24b895048e87a783708edad6582edbe9701beb6f4087a79ddc9cdd17ed9c9aec4b5ff6b89fc57a1d449a12218e07ae1c1534c88a12da8a70c5f91797ffccdd25976f20aa216e31ff1f7b5721bcf93f2ed85b7d3449d95aceacdb9b49a708c129982f2bc2b5464dbab7721f96d95bc286d59c6e5968aaa102d43a48037e9afd0f34c73d398c9694d3ffa794d99c99e3f37bea0db71a3804297b184d351e163d6cf389dbed579a105712065ff7ede7a5b36e515d39d6f43d7a0021c218130891b0a5c22b6153c5517ed2a5b665db1f2deafd9b106d13dc92bd9ca6037e3d065c265408274e7c37c2006700450825d12a03d33eef148336ff5305a125720653e7fc749846b9482601ba0d6b91e54fe71dd016700bdb335028249d7310f01d65a62e23b968a0837e02e02d09c83e06e6773dafa61e95b0e8869fd2968123506c867e5089c768a0bb422d243b7d743ac175bb4898e51a653cecfc3422a88d788cd5f74f66f990c9f4b432862431031419a74420314b34005f437d8b9590dad8b186a012c369c18bb6a8c5b44c46ccdfc2e961df023dc43f61ea05d1909e03adcccbddb4c5c9ac0f6cadae693b81a13113ab9814687cdfd880091e30e87b6b3134f26e5e1d7f66f8d14c6e701fd87d4358e0335a73eabac77ff475c9d9545a99cc23e8c78b5b2fd64a0d51936f588e15555c3a5479cf597b79772bdaa7d3570d94b63271aaaf489ece8df8d834e320faeaa7b53d10140e39feedf96122494c9571d175ea87933e007ba1bf8a02643d087cf78effddcae92c5c35d9ee2696c175e70c1d7321b3ece456addd948b5544665b89678542d01a651d0f7a6ba85e6eacda80a30f9dcd7e7ecee1de038ac7628d471dacda63f7479cc9bbc75d40b776a1bfe3e38706469f36053eb2272aea69ad7e80553798898cd0fb4b8508404bf936293029a37f1935b27722287e47c9dc850107bd8aed6365e368f7e1ec7915efe03d8aad6682b7bbc6e64f5189b1fe9dc394824c850909a21c5f58aedca3d9aae6dfb3166f13d7a3e15766e3a432fa8fcb53af4a72f7d9963d69f3b7a5d5d6781aa52f24fbacc0469a625571d4b886cec8e899e879feef9439a0dee3d749094d5fbb6ff171cff78bff7606f5ce77960bb4d3b7ea5a7fdbd346f2ae98e4a872562567190f25651da5142453bb556cf44d5e26a053dc8c003624cd9a35d4121fc674075181f3dcee9b4394ed6b1f1235aa91ac66e97576df6ca72aa44f471b9a54d8efb0311bce5498eba937bb2023100033eae3ba39ae3cdc7409a98f380fe947430ef29c699d298b1a065b9d8927226f4fe5357fdbc889180fa7794fb7c02dff1b8afaf0d884af5c98dc14b87a761c51a1e52293daba916fbaf52e1b8195d5e8587d62ac03877dd4eca3f1309d17fc1d4302bdd86034beb17748e9a04b5d46b100b91928d69bc60514222c82e0f44336d4a68979cf322630cb4f6039dae585d9c3b4c2e4a5efceb0a67433ae67c3ffde9d46539c82aa5e4cbe083ac54b660ba472587902fa26595e5806ea00974e5ba0307c7335f31acb2e8e618d9b4aba3e5ac321270f96868f84facdc42c38de3fa97caf833327d0ac1c4a6056e9526bc9cbda8db730e94a25e2ddd711e2fb36fe445f50c2f7adc3f23245f2720ad5987cfa13442df268768a44d98516aabd39d5a6981b99842c9dd79db64f1ccf2f372c41a82ed74343d80714b7a9bd5c53ef83e1ea2f62054f8a25475f2e1f81f8ef2ca298a2b788d10071a580e5c606cbd20a3a1f2b92812a5faa19f4c31066b98e18305a0ba9c973a00bc7793abf119d4a6b68054cf3ecc24a259a147e1e3eaf2ea84ae6e4bdfcb7e8187ddd8f6fb3e0ad1484911cedf92c72067cd3f484a8f82e39ebb0f83209890f8274f4f62b34c71fc139da94a810550270b3dcb073c40a560d6defa346767ed188afa2c27392ef0c2ea1d042cd359a9c46934e1ad19caccc23a2f3439c01075fbedbacbb25326ab9a92a3339944b77d9814190bd17ac2046fe19d324e2b518c91246335c7183aa2d2f7a178c1cd23afd36f5c148a385bd62cbeaa69e976d02d3d7e948d87b30fd92b2d8c9b64e75c1140b07fa3751f363535fbb154cf856f86d95041443a008a0a61216a8b2b5fa3ad93091bdb6dd328eb4640d0997de14814496b1d5470a3cbdf795bb2745ed560ef703539be4ab5ffebd98b02837cc2da015ee139f1a4f1159c1601b6f19945aef4fa24a5491ae4c422140a1252e7686638769942bc50475a755ab033ff1d861f00a7909065e9a5b407b18e50172faecebea1c9491f580994fe375c43b2d4e4a369e0244927fd782d1a81ba844641e2e37bd2792b981a6175cea8e2d26c4b3968afed4cf8fbbb3da3a1cf2d02a57891216085a372820c1c7f2fb3eca3d02420dfaeb4e2fca3f3ecda6c8b46907c3445c06a978b6c32001bca67a845226a0d1f5dbba805e15db156bfb9e27b485c47e2e1ae364601db20339777ea220d0265acbd7795060d75bbbfa79e025b007a4b4a03e4c27de35a3c008e66f483ceaffa20de637f77e96532c34c8a208727336fc6dcb0d4e65f36cd807eef1415e240adb406dd7d7f20d7ae677882c38e3b7845127d1d0e020d1c6258234fb6ec3bc996f402113921a552a8bcd22116bcdbf8d6f1c8764ee9f92df4a7308a70c939e6f57de5f7d06d7e276b6158eaa39b4a0e1134326eb3bccafa0d51bfc649840f55853a30ea18742661a3a43c1ad61c24254e2d41fe055e234ba30e6b1f9df0855d3b2bcf9b59c779c631b2f634b713f19f985ad695fb679eb8026c9f512e75d9a9477e07dd13248b5ec1650f4011762bcde1e8d16bb1bddacb0bb0c2e85bcd39c74b4f0271039f13e5ce76b071176df104b163782b46ea47e4f02062b47de0c0fbfc3e32cfb8daecd19bb559095135d63934dfdce90806c918358a1c6443aee65d21260e00ca37bbcc4be5848b56239e968e405d372e0b35ced1c3dac135876104c9d57b40121479acdb9c609b524b1410026be57eb2dec54e1cc4c3f692dc5d24b0378cb417659ae612ad73a81d04471adcba7f84f99a0691ea42767bfaa7f9cb9ad7d29773b2fd4abd030a657cd8c29439f1550f40a015da1ac1ee9040777dd1c1ffb8571a9da58d0d229f40fce8c890d9d8442b1e927f45af965eaf149ce96e29eadca10ca35ff733ea4c89db1e927531fca7d0880df0308a2479dc805beccc189b001450ae937498d5f69dcc93b02f46e1d3ed7429ed4b4a4645620af9e5c9fbe7f263c4900a710ee5d193ada29c5b4a1f9869224f9a018ea58682d7581f765553c432a011572080ab6bed34a1a2d72b5bd879fe1f5d73ae534e73b893892387bdb235aebdc37ff3e61aaf392046203864c91c87b6a4e97199cc926e5022f3dd2009ce3c41d2fe2b64918440b3d14ca4dd6c3f2bcb47dd93143a5c49ac6b0e4d04d87351f94b1c616654f33f35bc3879e052ca1f6a3f6aee82e1dacd93d0d39c22e0a23b652ca679c8a220fb85d2515ba4f09dc093172e8eabffebd61c7c797706a6de2c057bc2540be852087ae526f3f0b16ad710013d59584cd88d1ec91632b2472b46c3a4b29837b2dcd5a34a22117c75390c0fb1a92dae699b3e13e5dce2b364f724e814d458434182d7900819261d2e180f036dff89387f69ad703996deb556ed4023e7be2f8609953b26473f0ad444dbe7b9cff241b22f4965c01d0058c9a06683a3a2de1659bfcfa151cd610e4147e777677af9eb3f808647bcb15b456d158a8ae98ec2d3a62987a9cc6e9e73133e2c32b771df176c52ad8b2ea8be816cf3f6d533c84754a54421cafff77beb1cc312580701887491f6e8f5536cbd79e8bb97252beee45dd288d8357efa89175f667ca6b3e3a2cb71079ebd3cae610b592d4edcb0e35fccc22df323ddf2915d0a74bb28b4e97af74d544953ac17c5e746ab871ae7cfc8c2bb134813aa91280d5d44de76876bf00aea234993180bd06c41c047b28b8d2f23bd20cdcab7d7235aa7ae57e3ba11510064d17482d1bbea4bffc39f7b955ba5984125e9e75784d641f86197c7c3e9fa6a3d2ff95599d14671f75590eccf9c86df0a87e0c8c9bfc39706391ab315b4596c4a24f5cc529353eb4cfd9dee4e9ea166268e6001246636ab3b4b8bbfa49586cb0fa172b325d5e606bc8dee013393f4aace3000000000000000000000000080c161b252b'
const renewalDigest = '880a1a6b59557c14a99f0eda5a43097297fad802f0ef67eb0fd0f016c73fc7dd'
const renewedThrough = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  renewal_id: renewal,
  tenant_id: org,
  asset_id: asset,
  enrollment_id: enrollment,
  key_fingerprint: keyFingerprint,
  issued_at: '1000',
  expires_at: '1300',
})

type Call = { url: string; args: Record<string, unknown> }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function renewalBody(changes: Record<string, unknown> = {}) {
  return { envelope, public_key_hex: publicKeyHex, signature_hex: signatureHex, ...changes }
}

function fixture(options: {
  outcome?: unknown
  outcomeStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args })
    if (url.endsWith('/rpc/sentinel_enrollment_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_renew_enrollment')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? { renewal, renewed_through: renewedThrough }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentRenewalDeps = {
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
  const res = await handleManagedEnrollmentRenewal(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment renewal proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentRenewalSignature(envelope, publicKeyHex, signatureHex)
    expect(verified?.renewalDigest).toBe(renewalDigest)
    expect(verified?.publicKeyHex).toBe(publicKeyHex)
    expect(enrollmentRenewalIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentRenewalIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentRenewalIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentRenewal(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V2\n' +
        `${renewal}\n${org}\n${asset}\n${enrollment}\n${keyFingerprint}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys, malformed shape; freshness stays SQL-reconcilable', async () => {
    const wrongKey =
      'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c37584a6e4279aecee130eea890904536acf4553249923d4f0eba42de40472cce3349845612808d0e506b04e4fe1781b1c2aae0d61666c55401e81c7a97fa96806ffe1b720a40e33a11769b141aa0af327a7c2ba390d14185dd554bbd46f919d43c7586438fd284f7495ae584ee953852ea411facf2a6e1b95619f399dac5117149c8473d700e6905661b76d7918ec0a8db24e91ecd52ab2e75774d555ad3e28e2e946dcf0f45e6312b26d362776f5d55054978c3b241486535451b889ae3a6cb249a23cff2a99b9c1ee40430fb4628a5f2818bf94513c0e11061a2fbc9f4b0a76855b380a765812427657cef12cffb5e1c92e62b2f0ad2b42876e90669b4563ea609ff141cbe8ce9738353812fe2747a72e42eb6da23efa362bddbab852b087dfc2da6f4ee3207b1337ee15ce98942f0f14c176170548203b3786d68b49bed1ff1b7004fe86b35f2569190312d5a96e56a440b1cdf4749a8d72db60fcbb4533bfc08e9edd0414950eb2764c11d5055489aef5a2b9c432a6f71704d9c2d5a4adc8c77cf4bba50f002c7c169b865484c8ab2a96075b2a7e9935a4e4bc018aa7c07066488fd31e50372c1132f46440dc51f2e5f0561a28f5e4ca9a8b5b25c405fd626a7b86e6f4ce5e2b0baad4a83ebe197ea9e0a599dea31af1961adfff5c04ccdc5e917dd647baf5d3d0675d8cb84c74fd42c3a8e9af622b73af6135981220178aa49ed6f7ba7f15e2b469702fadb8cdbf82dc472e505d7ce9a108470815ec6a8ecf5148d7f12cf3ddbebde919fdeebf1836cb82038e5a167a58774ff2dfe4f8091d2b6b69f8620928df11312d45bd9125b8fef54d81c69c438d547b1304a390613b4c59063df93044455555e924843658f6943410359178cf66b886629be697a5fdfad5dd43a0e5f2249590f6063a431c3ef4f5c06f1726e144b041a882165515a82401eeb1cece050c5c211cdd6997d27e452681aab514b5635c3000d7ff2f8ab83f472fa2476be4461f51bef28c48a12dce04e28018885af938cce33e9af7fa77b99708ee7198fe4e0ef0d294828dc51f74a62469d1880967367b56cf470314dea7966ab9fe7fb36424d5642214e85d3e1f18250be8016c91b55fd6e6dc5cb55f67725ea5205945c8f1f833e4de81858a2afbb577aad41ebf74a4586dacd9bf3f85c9117d91a438cf0ff0ea7f94d0aeb960aa89959a661eee6883c3bff9eebc6df57ce0d5c8dd10c568c4149568768b3782bd05612146f850e2dbe7e67e5d1f1df19f2e61f3524422a587ae1f0515e8c54cf388c9bd005ac870600b547e6c58d2b8188da9424fc265883df0ff6a1440067b5e9dd7e7de3aff619a17091b40496661c70d2182a2e18bd665da0098594a91874c1fee87813db053faa183283aa1cdf32b0bd6c89b031810bc7a6e58ac9bcd607d24583e9ff9938a85b866d30bee6714e68001f5332775443094366b52db5d52791aaaff45697a8ced12c942eaa35d93e5685ad4567c5fb04ab85254d5f08fc3d484870bf8fe8682dcb1162417a892b9f564885aa9e207b8f3d44e48d4be8316bb9436ff0cb1dcfc3ddcee914dd03352d963013bab8235536ab6a72b786e6ca10f41830ae1893607e3b0fac7edcd95c4ca3002429821773f7d1a1468d98eb477d90c8c67cb9826d18d7b1a1a3d77878eacfe983a97ebf0aab885072e1b4c937f384baef44889cb4009fb527eed4b7d1a74c2fe362f97e64f5b8126db8cd3dcff538b3e58b67068858f954f457c8cb48831c2154378f964de777b6dbb4154d524922818ed3308ff607fa9f0300b4735c9014714d00758323af4b1e258a1fd9a52ee5117836bfca2162b0fe3665e252c55a4fddbccc8c0059758a30d6d22d0774fc57d898d321bf7874ff5b949ee3e7e6b1b6704a135baa299602d633ae8dcee4288fe0d48b14d4f0bc2e4579a56bf69ed7d2186d2da52730ef752743c52cd2e801d4c1e029994e23a98250911fc8b3d4a0cc6a9b4522767719c73c69a6189c8865a7a37c00540bc74ca1c5bc6c978fda8eca285858b844f2596cb19d83ea77f064734f6739edeb042516617759544729cc9255115bb70ffee2976824ddeeff8b5397fc91f1d75ad1d5e5d39b2b89e9d6fbce2ce3566960cdaf99107f58a6675fa5fb8ff45c14ec5dd75d4589e430551cc37ad75c034233093f4b08c9d62b271fcc9b1c4b48cac5b83d34d5e40a37a94ed5c79ab0dedf6c7d2cba5126b4d4f1025048160f9dc39919f827906413e9b0f2eb1f7aabe2b38f8cb63e51660bdf1b374a6b77a4a1d6f12801dc37fbcd50d5286cb6ebcbb7322c819757917245475aa930a97e5089f78f5cedef586c866c886fa7feebb53449a78e4789a4c17d938b8a980d3bb8c1021e96a8f28c39ffd73961bc8167b5fc65f746d72b8037ebb48f050cb017c5926a7eca3c73935ab7961b5e3998b2e0e218da9b8db376fabf666f7683b9bfd250fcaa7f3dce3587aa10ffaa641ea7037834256ac897702fb65d589d66e8b9ef53b9f377791a409b23f6dfa925eddb1b9de2b1cca56f9f39f0c308700731dd9d651533d2c07dee1c09637ad646cfa04815b25052156af2a130c9e822b12d93f001369aee447f81cb120b2df5a3af64fbd5b8b942d5758fe4486fddb2ea81ed9b7141bbf9a546c87ce494c537bc330e05e364e2663d9d64bf92da3016a26f6840852376e199759cc3d6cc90369200a18805fb6bfb43336fe64d370c8837b0cb4d53ec03c6cf376257d4c4'
    const cases: Array<[unknown, string, string]> = [
      [
        { ...envelope, tenant_id: '00000000-0000-0000-0000-000000000009' },
        publicKeyHex,
        signatureHex,
      ],
      [{ ...envelope, key_fingerprint: '0'.repeat(64) }, publicKeyHex, signatureHex],
      [{ ...envelope, extra: true }, publicKeyHex, signatureHex],
      [
        { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        publicKeyHex,
        signatureHex,
      ],
      [{ ...envelope, issued_at: '1000', expires_at: '1301' }, publicKeyHex, signatureHex],
      [envelope, wrongKey, signatureHex],
      [envelope, publicKeyHex, `1${signatureHex.slice(1)}`],
    ]
    for (const [value, key, signature] of cases) {
      expect(await verifyEnrollmentRenewalSignature(value, key, signature)).toBeNull()
    }
  })
})

describe('managed enrollment renewal endpoint', () => {
  it('verifies and renews through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(renewalBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'renewed',
      renewal_id: renewal,
      renewed_through: renewedThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_renew_enrollment',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_renewal: renewal,
      p_key_fingerprint: keyFingerprint,
      p_renewal_digest: renewalDigest,
      p_signature_hex: signatureHex,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...renewalBody(), extra: true }),
      JSON.stringify(renewalBody({ public_key_hex: '00' })),
      JSON.stringify(renewalBody({ signature_hex: 'zz' })),
      JSON.stringify(renewalBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        renewalBody({
          envelope: { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        }),
      ),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect([400, 422], `status ${res.status} for ${body.slice(0, 80)}`).toContain(res.status)
      expect(calls).toEqual([])
    }
  })

  it('lets SQL reconcile an exact proof after its signed freshness window', async () => {
    const f = fixture()
    f.deps.now = () => 1_400_000
    const res = await handleManagedEnrollmentRenewal(
      request(renewalBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(200)
    expect(f.calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_renew_enrollment',
    ])
  })

  it('does not renew on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(renewalBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { renewal } },
        { outcome: { renewal, renewed_through: 42 } },
        { outcome: { renewal: enrollment, renewed_through: renewedThrough } },
      ]
    ) {
      const { res } = await handle(renewalBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before renewal verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentRenewalDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentRenewalHandler(deps)(request(renewalBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentRenewalDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentRenewalHandler(deps)(request(renewalBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local renewal-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentRenewal(request(renewalBody()), f.deps, allow)
    const second = await handleManagedEnrollmentRenewal(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
