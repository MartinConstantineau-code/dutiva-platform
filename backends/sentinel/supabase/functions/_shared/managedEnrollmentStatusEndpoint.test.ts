import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentStatus,
  enrollmentStatusIsFresh,
  verifyEnrollmentStatusSignature,
} from './managedEnrollmentStatus.ts'
import {
  createManagedEnrollmentStatusHandler,
  handleManagedEnrollmentStatus,
  type ManagedEnrollmentStatusDeps,
} from './managedEnrollmentStatusEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const status = '00000000-0000-0000-0000-000000000601'
const publicKeyHex =
  '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d93cc29bfe3d20ee757208474ae627c6558d3f6428c902963893098f4dd7be4989fd845238ab37b5f06ec71b56970868012a8254a9723baaa5cf32a8bb9c56d28daf1097b8a4b82346b4cfc21904b497d0421fdc81a3e381b51845e5d3a002e8df9bb4b16112cd2bd7052866af3c57ecb101864eda4b6a19ede19e635274a04c52238e90e4e847bd36ef9d8a2a25883185fbe21e1ea97fd268778d69e6eaa0e3a1c910c9d280ff452b49b6514fd8cfe8fd39fc8bde630d7fd0ee1baea6f54602743fae3681da5cd6fbe9255049f475ca910946c379f69ae894bab8b93603b7382f96ddbfd291c77eb581edc0dc0d1bdd4c75449c523e8b4ba2269835c161edd827f733ade20428ad334546dfa8e40d41c8437e30a6a1e00e229330b9e5d17f41b37fb362f7ee15b4c4786bd9abb77431d33856da38746bc9379b1aa0251ba6616034175af9cf564bace07938f8f98fa9d69f38da6767450ceee84ad48de572b9b3e61806a1bf6f5a02d0234d02593301cb4e818194480a767206994b4984f1e5b23df8867c1aa6fe1d782b7c828675574d36978ab696aadd78947e3446e484faf3d97157cd3961358369fe65944223ba96daf467ba6237951576cfce3ef0846426f099a27effc5542096bd7c5320fc3ffc4346d39ba09e12b4bfb2ba5e145892bc5e8dd5519841c41933245f1930c1bd2a2bcc0687f4d6138f49d345b897efc71062032330cf5aaa9e97e891f1ef9b84f4813b53206c42ee34211582621bfe7b4255e54898cf680e14212696d5c0a6d3480cdefa1ad9b125bcc5e1f645bd992c4627e042861c5d7267f79eb0776ce2aa849c2b5e42a4d0f5353fcaea2289d880ee634efc8e1ca1a2d075e77459b909a7042e517cd34c1341d5132b7e90f3b0709f8fca253da219cb2ad4d1b4fa0431c55a24bd0eda3abad7aa4699f326dfc1bdd3eeeaac9a17d5ba46d94a9ab83f1271dd41d0d5c45eef4e30b69bac7d09d4fc729fd6099e85c858fa3f2cdb9d0345c5cb53e73c6ce016e998568e5979f2498d5513ba67c79d146963cd92e6deec8f038402071915b3d8d94af14dd5580f8960965cabeb0d5b86e5c0cdde17e396bffddcd41cc51b7458650117b4e49fa5e76bbaa1abd089bde0626eb44a325c38c15604a43d1019af8783d116092b29d4dbe283621145f8c04f50e6f8fdf507b5bf74405ec2cb19fb8890fc35b58c5e9902f869d613ef58dc7657fc9251d16207c8aea6a26e303631c299323f809cc352573f1218873c7cf0aef1c74edc9dfb574047d11eb6b77594664824b354007be6579eff81bed50194c92c66cbe0bb1001252336f0b5254b0a59ea55cb85fda5b132f126fda4c146e575c21f28ba7c37734a07f27110bdb709c97231491b3bad5f3f73c52569e525e7ec99d14c349170f24c0fbc45c36937062ab7e86e0ad67c9427b8a1482b4defd5b97d09f7b623a492ba4caf3766267059fed9ff25a0847c7acafe502f438a8f7ff3411a393c877849d683c5b1976a1d20b3fcf27f2b5413651443cb5008462b9e65e42a715409a0e46eeac820b5e0057991231fa5f1d11cace2f547117507fbb965bc42e39459e6fdf5b14ff5559c1193d5e5e1cdd88f0bb53d023aeaa030c2d8bb413d3af08c1a3dcdf2aff61e979b11b30f0f55647100c450787b47672f4af34f3952fab67afb1f763d6b72c9c5b5528ea93dbb4214ae63d8d6ac7dc6cc6053cf89a659ae04d918a96b4e25a275b65fdb5dc2f8afcaa1e779a9490ce10b4fa3914bf3870cd7c510c4690e61ef89ce1fa3fba1b703aa8e73cafcb6db59e40b39678a47d781812dc23d603d055da65603177081aefd2c7246886d6b4831f5bcf89b1ecfd207248ff2334f65efb0d143af85843bd5d66d78cd2e38541657e56e21e99b8f54f6edd32a68428863e0f136875b87a8415116a026ccb84768e2405f7e37d200a383b348a695312c9291cd295424cbd7ca08e2d5065778f14ba7d339113c181cfc184885623f76dbfd76b6ba0e1a5590b2c323f51e2c60d40ab758dea7a46b92cc347cbe95eea05300f797053fb2f59cdd60808fb2c96900d03aab5141e00e5325defbac82861734c51f572facaf9aa57bcb18073e6e04cae2df11a5b198a7baf0d37d0a69594836a6c785b11363f72bf604c08bd732c241377b257644628148e8b83837b8ffed8989a685fc919080d9a61d4847e81982e3781937ca1ccfea68fc148e127422266d91606f7f71c5227a7f9ca31579d719603385b1a6b9a97ba5b35ba6653a2787a1da5f59d62fe1324c7cb0bd0cc5892bfd41612cf056a448edf374ee64a1761268b98843bce5c2f43270ac3557737400f50bbc373204051b2c00b0931b9cdc32210fd5d548e3c6e52efb166585299d7d8a637e5512a5821eed4561f01cfe29d4b794a1525374f54ce1f72aa9802725efcf9f5534da3a5d30bce07c231a05cdc6d8afa769e3f5670734f19dba1c0c18dac27ac44a37db431f332896584d90ebcbd883bb7ab0eaa0482a11554d07182bdc46f3cf84f9cb104d81c46fe922f3015738b91f387ac5fcbaa293d7e7b45e530a5812de2f9bb54bc335e7e32921c57789bb02bac798d587a30902528e50801bde312ed5a97c7499622b52526dbb83332e1795e5cb70aabaa6b345a59bc2007098f8b3e064f3eff46018ab0b2910d065d05f788f8d26bd025642cf8270ea4fc6ec3fcb648fdadaecb954f573f124aef32baed7477fa7cc1b0d878c20ac49d149dee'
const keyFingerprint = '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec'
const signatureHex =
  'cd84a2b6bd20ae1ddb215e5f8abbb6754d31be25e7267cd9abbab9fe6e63defedf748cac9bfb40196f8ae56174d5e05d965de7a1217be11d470bcceeba74be0fcc5461eb0cff226e8e64e095531ef4b867953c7611aac1df8ca3ad1f5843f71a107ebd3adfbee927a00598572b5bebd6c562a0503702571db71d9205b7f019d146e0f055cb52386c0090dd7dfbc034a3563200832740d5e5ee6f336b4c2330ce3b70449dee33eb70a01b89b93bc37999e5700079c6ecdb9a1937a8d6fb6aa29f81b3606eb968e7b723f8c417a20f582e248914896775f40d8113ebe80fbbbdc965adee9dca9e74f01a914ef5d61a54984fec84f0430d40dd376703f449bbfd783197d77f5bd35864953aa9de39b7892ee866d4643fe92b013e3423b7ad0204c20fdf9958a0efae499d7e792d191a4d703cf953b32b4e327d39b07378294111880c7ce5d432dea923e337641c51216055cd5a76ec493c84ae41712dae2f99cff9ecebb9c9125a17487aa7372cb4d7f9a2c2eed849b105c54b69b9a6ed6314242cffe017dc6b3a5511571b9f2924b916d4de0d55d9b99e9a0ce21abea4b8388a2560b17230ebe7540943fb63804ecf964b79b2454776590d50bfec99a28a37056dad27832d0a7e8736b1cef0440bcf5bb326bf9f40e6d3aaa45e8800f8dcc2d70efe1a78b785b0b2d49ce1bb81e7e21e6a7a0bf0fb085142761ee499168ee149286ae576c8d29a666f9e143352a4fe20ff2488eca60cd31959a0a5735b92a1f4c085d8fd6c92d07ef43f52c8da135e658d464cdc91809620bb2bfffb1c495ddd13b73b3b5b1aefaba7b24b456202877ac6da9e54182ecbd8ec8d2812cb02fa5bace82be82984456735b7b95023636ab6cd0e639aa8f738fae975ca6b300b11205cd154d0896b092a41152699d862f1819a0f9d960177194e92f84f1b31f711ad156949ee5a9ed97a0bbbeba92d165f3ae974462ba7e745969fe05a5b1a1259c80caaf7d1e7acf59b9cb428c96020099cfaac64f4716bda836d79fe6dc88ec55f863c33d287cfe399d2e8d3b75bb214efd99285bb355763de6bb3860c872e2e0cdaa8f2932d804c05d456d14b638ea5e2d2dfe05abbe33fe754d165f85423e181aa7e59e54d6dc651547767f4fb81bec5f82850e411b451ada48269434d33acbf57e675ceee550dbccd7545585b14cb3b47902a3b3754b4f6d32b558fff6ccb0a8198232fd808fab4e9988ddd1aea7997087d153a451587b46e296058fccd34554bd56209020137aca8dde86bc3bbfb967a3d31a9057f93d13ae6e35d2d59e926ee46820d0443daecf4a1f66bbc8505d5158d3889ac9a4d67474e3dba9a08d144ceb12897a6fe6d6431225dc9d79ffa70b3426772db9f378566a1bdea0762201f4c0486a05304ba4d0174115bf6e018d88a08a60affb63709c9ae729742f725932ece11b4a9b78513f7369193858d7e189cb3701c11071642aa582d0ec6459c01b2209df67b2a5d3fd17b29345ecac31b3a1167a40e1784a62f35ab485cd3d2e18effedc10a9b7cc86bfd8f42fc86708d639be9fe6cf01676b7a487ae710705f89995919bd2d3600d131f66f2edc14709801b8d56f16272bd88ef95a03b54098191eefeaaed27c1b1bc1b4385448fd709d10b696c50c88ced7801b7db97bae6400420cb7811f66643b0e3465b7d2d284bc7665a42052b6cb7af1dd5785ebbe6fac7537a824d0e084cc19a112f76e9c19fdb910ae9c8197011a4c43ab9f35ae5346b1e967a443f934285ef62f8f4b0f0dfb5b948ff6f656fba2cf599e282fbd795b022d1ef9ca9fd2323b532991fb84a6c9a5b581ed0da992915dd8791048daab6a502c1d30972112ffd5b29ca4df0e30deaa50f5ef7409a851fc83b436c7832f25daa9472b86b18564084c36d7d51edf7de29283460f160ce9c86a01ae699c0acb6e50183c114d462134d8caae28404cf75d60aa33bfdbf517999a4ef5a72ba7ba664b443942cb668a52a31fc764fd385a3a9f101a35cac97760bba4afdb52f0c6a479729c2d7dd7c3064a5b9545f8f5859d574d0c29a47f7e11d1a4047d730e9b6bbd3dd63b421b027a081a1e312634ce25418d032cb802428ca516d656d01de394cef82575a11c24bb243d962fba702b43cde96ce70e67c0497450d8d588e1a06984d7d6f20f787275c6d8e1b2aee388cd849ce65affd7f475b4ef2818f9cec89ba6531ac6cd1aed25d3593328bfaa5441e77b91be1e068f38638c59b3bef77673b865b16cb3a25469f89258036dfbfc81e93852074c34e8a83dfce05b7a9d3d18979f51217bf18c787ceb4add812600204025e1fb93c71d441dfa6d8e266af6c56a745bad4298da9389fad01afc11d6e0039160e90bda0cc4d21c824d823e3cba011a4fc0013815ba91abf08b0306c4a5126fb74a0b96256d2ca34453b2ac8dc685014df75fd704f159a7e7fe2aea016b88bb8326742a9ae236d1b89515fb8e94879f0110d3aecfb0ad1ba829776268ee51bf76d515397d644b48902a75a00307b02e54c834300345e2e3067066c971f4911c690c48562ab2fcefece0ba913d0fc200c00117a00da3fde1bd1b2f7ff323b8b1bb1acd7e73c16cea1ff35aa38cf06c9e1d0607f1a532fe698860833ed84b838d4035f1ab481b66b71a6b18bb09c8c3044d80004421f7e311cfaa4ffbb35c9b2d92a319370670b8a3b6e9fb561024da341f073184b1ec9c2480189bf796ba06a6a34913ee17664aeae5767ad57950f49a851b1c145eaff0b8d6fbc2cf48511a53f30fedcf72eeda705048ac917c0c787507e633e95be472b55feb30a02165e4f8bcc1bda635e4def332ff0d20237dfe36757a404010dba0765dc4bce147c702523807520d12837455452dc1021f100d80725ed624aeb86120688847127cc1318ae2ab739d054233159a24dca8fa0d4373b028faecd06fc5ef0bdbb4b31b37b25c944e0660491550107c21ee82b14ce384399860bc1e3aa964fee8e1d775159e28d137610fb7c0b60ea0b17b80c2241d87235dd519e5210d1bffcc6b093517993b900d9618918ff4f5a389da591e718700510d2818ae1ba4613a5bb5e2e910d312ffaaf285492ea89c6a8a0c4e26ec5c4a5b2cbe0e61f3608c9a6f79fd075eeac4b9bd1a6ea4087a8b378ffb1e6e73d3a4103e07d5fa8315ec609200f45b92f5c5386384b4e38d5bc21f9bcd25b9d7ea33cf9e5d96c81428da63369e17ff0a302a9bd7208be352f32d2955db13c8b9f08c126463e4c71c59a0d7f36c51550b59ef2a3787b662468ad18ab2e179659d5fcc9356cfe0491581db85baf4be3fbe3a34b454581c0be10a438ade226b1f65084ec3141d9c1c85b512f8b793c1716f2dbd4236e4550e1ec0ff4e4023ef856b72a510503c82455643bd87719a0b823b4487acb42acea60d17a1343a04d3086119535433c3b6dfc93b478a66d081ba417be774ce110f15b72e2e23e2f9ae43d4ce4721211edb1e550d7834061e9c8cee2376de49968e219d316fe2f3b85733219d16577ed9aa821e01dfe1323c06a8aae19b676d1d6d343f61f79ff758b5a607f545f4c8f889a8773e4bc78e38179f2d97ea5750f8a3f67f390fb797e2e50b98850c315a85d99905797a2824460821d6da251bca6566ba0d81a27fcd3a292dcc82ba0c3a6568fee77ec0fec4efef6fb4dd00685bdb4b1532feb49f5b1139fddf4354674c2bf3b3135633cbe5c8c8a786aa51c558373443b434421821c7c637baa981909948fa6f553207b332846e62a26632947fbda92b9cff51db70838494654b6f564d40c44fd8a3d98cc783543135bef9816801d0588171ba70e5daef527cd4016fc89668a7388bb4220159ad82305ce56594edc1c9d45aefc85fa990b49d3ff9c3e16b928a24dccc7f3df469cc9347f06b4f953f9d298ffd9b4952e9cc60e75c445bb3dfb5437335c6b32e755a15e2c1dd87df799b1b6391c8cc75e98f1e7c33aed91f7fb91e976d4acb72e59fe34243b30268dcedf56396c3cbbe03f5a6ea4f5f73b4674b9121b69091c5fad5ce724f1086873c00e2c469e7368b4eb5d01740a60cdc0e57c7a7055245e64afe8aac412a06e742485caaacd648bcaf299d645c0cdbd8ed58d8f3ec19d345273532257e110304098809e4368504d99f39dbddbc8cee50901487fb3ae3d0af75113d2558cba9079861001995a557613f7203a3170cd3be6d30cc0e142b654d466535f833d1462e4122c82537d553c2f3bb20b68762079aa6659b6fb604fc1aec903ebcd2e005f8c9e3501af6cb75e0d5f6acf7dd0d68a194b36dcdaaba98027bdece8e3921c9337eadcfabc55ce8e1a0b75724e7c0f2ac1f1baed73d7d9f9de4987239e8da627389dc88a5ce4c6002234f2340f2217fa3004974d177e26ce5b75f76c9d3e863510f403495a01b648547745f1aefea0ba9b65e6f3f2d297d817de25f2512730375f678ec22adaa6b62e052fe505bd0bceed93b1cfb1247e598d46a3718d0b622b7e55c1848936b0f64f50189cac3463f81d6b71dc2b26ee4b9e03b640ddac9b2a52defd3d2d41da87b63acc1d90d28f720c5cb32587febe5507b282d999439f368db335aa29225dfc3efdb02a29e1c6931793d30e813ecc2436b30ba5aa3f0999f9fbf2b9a668f727592f58bb9ea0ca8afe2c6645e79718c89df08d06233649673989c32b45678c9ca0b0051b1c54575f830b296e78a9ad24344ab2bbff00000000000000000000000000000000000000000005080f161c22'
const statusDigest = 'e8ae35a1b48be25a14f4b3c9f5dd1d68630ff547b9519546abc5af1a2607b909'
const enrolledThrough = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  status_id: status,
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

function statusBody(changes: Record<string, unknown> = {}) {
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
    if (url.endsWith('/rpc/sentinel_managed_enrollment_status_poll')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? {
                status_id: status,
                enrollment_state: 'active',
                organization_state: 'active',
                asset_state: 'active',
                enrolled_through: enrolledThrough,
              }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentStatusDeps = {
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
  const res = await handleManagedEnrollmentStatus(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment status proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentStatusSignature(envelope, publicKeyHex, signatureHex)
    expect(verified?.statusDigest).toBe(statusDigest)
    expect(verified?.publicKeyHex).toBe(publicKeyHex)
    expect(enrollmentStatusIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentStatusIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentStatusIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentStatus(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V2\n' +
        `${status}\n${org}\n${asset}\n${enrollment}\n${keyFingerprint}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys and malformed shape', async () => {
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
      expect(await verifyEnrollmentStatusSignature(value, key, signature)).toBeNull()
    }
  })
})

describe('managed enrollment status endpoint', () => {
  it('verifies and polls through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(statusBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'enrollment_status',
      status_id: status,
      enrollment_state: 'active',
      organization_state: 'active',
      asset_state: 'active',
      enrolled_through: enrolledThrough,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_enrollment_status_poll',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_status: status,
      p_key_fingerprint: keyFingerprint,
      p_status_digest: statusDigest,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...statusBody(), extra: true }),
      JSON.stringify(statusBody({ public_key_hex: '00' })),
      JSON.stringify(statusBody({ signature_hex: 'zz' })),
      JSON.stringify(statusBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        statusBody({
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

  it('refuses stale proof before database access because no mutation needs reconciliation', async () => {
    const f = fixture()
    f.deps.now = () => 1_400_000
    const res = await handleManagedEnrollmentStatus(
      request(statusBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(422)
    expect(f.calls).toEqual([])
  })

  it('does not return status on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(statusBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { status_id: status } },
        { outcome: { status_id: status, enrollment_state: 'active' } },
        {
          outcome: {
            status_id: status,
            enrollment_state: 'active',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: 42,
          },
        },
        {
          outcome: {
            status_id: enrollment,
            enrollment_state: 'active',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: enrolledThrough,
          },
        },
        {
          outcome: {
            status_id: status,
            enrollment_state: 'missing',
            organization_state: 'active',
            asset_state: 'active',
            enrolled_through: enrolledThrough,
          },
        },
      ]
    ) {
      const { res } = await handle(statusBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before status verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentStatusDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentStatusHandler(deps)(request(statusBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentStatusDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentStatusHandler(deps)(request(statusBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local status-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentStatus(request(statusBody()), f.deps, allow)
    const second = await handleManagedEnrollmentStatus(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
