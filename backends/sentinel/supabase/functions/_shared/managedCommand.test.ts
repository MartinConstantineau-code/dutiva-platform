import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalCommand,
  COMMAND_FIELDS,
  parseCommandEnvelope,
  verifyCommandSignature,
} from './managedCommand.ts'

const payload = new TextEncoder().encode('{"fixture":"firewall-policy-A"}')
const envelope = Object.freeze({
  key_id: 'fixture-key',
  command_id: 'command-a',
  tenant_id: 'tenant-a',
  asset_id: 'asset-a',
  enrollment_id: 'enrollment-a',
  actor_id: 'actor-a',
  grant_id: 'grant-a',
  approval_id: 'approval-a',
  capability: 'host_firewall',
  policy_version: '1',
  parameters_sha256: '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
  issued_at: '1000',
  expires_at: '1300',
})
const publicKey =
  'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1e014d15aca4b642bb5415f4cbf95a078c8d8450f2267040e0e168a8083146dc4daca68de3376568c9bb140627f29229ed72063f265706e1624e6d8dae0a34ec3a1dc6404da171e9fabe17e584ea06a23d2e7fbada0b21e351d7f29f714320dc4319914abd1ab8ecda55736ac62fa7115bde1a29928970a4626b3b6b2c856baa4dc0121e8e4d0043a56f2f7ede5afcae632574477dcce704a9446e5ab9eb9ad8eb6c7856339c85460ea8d0dc5374ca0166c9c450de483ca4cbb5412512276be18bf68cfd6478da4e7559d95cad5826c7a8d5e7de7335deb732b9d8e78129477fca3d0254496b4c9c7ea64bb34e9dc294eca6d50a3a5b9a7c25292e096f787e597da41589f4888029cf20936b2658a9fe7383b9cc94f77be7bd0e4fe72d8308028a25502693ae0fe775c0c136661388572a50bcae3e808fea951e3183bcfc09bca4f79f061190c720d3212f56c2c50fa7939eb63f9198007a04d92f2f2acb7dcd94f841a57fa445d127a02475758a3e6ae759c44870314e23f9e549d28a12d3fdb8e115c6cc56260ae63a0ebf33cd934adff7070945ae53f8deec35ef77d5b3e9c104fcfb11148a7bd54ffc3b436baa795c231c37ac2fec7ad131dd544b0e7030b63056f32c780feb24d7a178e3262972f4e7e2d3b1b3021fd791eb7da1f2cdc319ca9889b6392554574fa291bf0297bf4fd627cb09d7e185dcfc0e181f2e3bba19718150df4f9a35edd6d1dfc0885b9352c934641434e760e1dac7105288a250f6411a42f074603a7faac7875d187f75686baf8820ce11e0399e6f0022ba949ee8dda356ffe1c11ef55fa1ef993a04b9d96bcb5da2160b5d5a62da6d2aabc154caf0802c099e7954cf07d0a96c88ad73f5d2dd60ac977142d0b10b059860a5e2f1b9f9d56c9a9a5ea8e63afb0b69039f488729166cc96fbff189c8cbb57f1456aedce209764572c1069c901021f4f64fbb84dbb49a3a38ba1ed15893d68d054ba47c812f58437862ef63211a900b350827074c63bb264c07e8d4a5bf3c709bc57e62b96c4584837912a5173f71b767c39852d03471be6d38baab819d069b91bd71f6a00b353a9902637666c933f8213e857f8a26c058bf4ba1be385d81c2191843a41ae6d697955bb4cb7b0b01bcb14e37c4dee9cb4253f8e01fd4fdf87e1bffeecae7f0483ec4cc89b85876c1dd89a70b41092e15899feb65b18c0df6998ecd0d2562964c85098bad14ff24ecd4ee3cdd57a8ff5bb8baef49453367f49a0b5fe9b18437a8f9c7bce69ba87723c0de94509a66158a192f250558aec4006af0f1fee870221491f406dd3df1f899142ecf80d3c90f28dd157c61cbb2a33cc9771c41b6076163c321f4ade44f40cee6b73446c4448b4cb584606fd50d1e3385a24cc1712e957e7d335db37fa77be040daceb4a89ea2b961ca25c5277458c305513c79c7e1fbffd2bbba5b0c601192c287011ee504572dbf7f223020a1b2805a94736981f6663e2c7c26a94c308bd25391ad5ef50c7fc6e17d9ec8846e2bb4e7a2d685dfa4cce4ec3f32dc6da32f820a745877d9f77c22b7c4e19b456dd96c620384496ef0b6be0416eb0c7cb67cefb3e9d8a9e40566ca2ced0bff2eefffb111276b4e224533111dc8cbc0fe0d848c476a19fa0d2de089e305fd44e5672e5f1c70f0f959cdb24144cbbed10399f0b419d5a3976a43ab4527f690e5a8231ef09484d3ca53a68cb38aa7857cd6695640a0ec22227cc858661bb43c254332a70f21a4e6f4cca6e83a1940c9d2315161526f524475bbf46a0417f7eced92cf47248e8e9881c246d69637e74104ffd14d964253ea34fcdec578dfa8d374bb4b51f63256109ecc521dafbc03234bb506a0fc00c746a9705fafe942eca9670c8203d05fff738dbc94a98d1f271b3a711bf792179c621d491207cca0843131786fa25474c8bb356feaaf08d65f4e89bd0ef6103fe0939fb61040bc9ee7be4a8f03210f1d740bcbc8a03b4fffd4a0cf14f34dc262ea4f77f6254ca1c65e0e979774310ebf609685d7f69e17354867c952c979ba85fdfa442a39c0bb05aec212dc9ee134c6415cefb39a7bc15b83817cdbedd3bd9ee2be99a6495b1d7cdd8890eb73610b284eaa0fb594482ea5235cc715592c94a5536b0634fa15bb4ed27c7e30f69bafca5fcf74e842c1760a890975d7d83747214e4d20f58a5675ec9f5445e7e7f197785a238dcc6e638073ada48199aee45e1415c8e1eb72820a46deba0c58dd921dbd4d2fa3c84e08c63b669d9b5c42fd2ef7ddb0fa8d902eaa366b686401dee6cb9b3bfbc8ddcf46838583f8623c4f56216dd2945929b8caa0bca15e742e280b695d6c64b831cf88df4fca88adaaa98540a285112c73e4ba8122f719172cd11d885fc1ee788868b540a47d56d64ab6ad0b341d0d8699aebb93ece9df1ac113cc51d060b9eafd80444f35ae6f5bfedd8f40369a542c14d7e067a799c82346e27bdbc87979bedbfd65679870d01e4acae211d9efe1e8fdda4f2d2fa2de7d98447322a0832be85cfb338584ab09255c8e7cd701f0f66e06615d00e8ebdf144f6769f196560ffb9fab84a3a78b571960e007ec11978896a702aae2c7c4ed8cf5892af8b29b4fa3d8906e9335a378f77cf8558425c332299dfe2d61a17fa24c295fcf0645b8c20cba4d4bbbbab9bd2686a307c41034292aa8e9f4499e5181976b76ce989bfda862019eeb1490ef5d770187b306d0422b1b34686b4874bf71165a7249ce9c92122'
const signature =
  'c30144a947f7388a385ecfa8161bafd35a717ff8c471b7460fc03b4305b25b48fd5cf7a2ce9eb7ebfa1d07ad7d07d682c99b32ba4e5ac0726e8c049e85fe6c099f69a8e6bc7db78be04ccae13be1114534a327d3f179696d402b585b8dc7d5bb324534bc747697618315eb08cc28314591eaed81b4c05be1486bb06c90ac924d1c8a697577d29fdbe5bf2aa4e65c7eddc77b0914b8cc0135d680e6818bdeec227756e610a25f6f9732718fa907432e140dbc7f8ea18a9e2fc4ab323ef38e9109ea0a7429d42483d0fd560ac63f19c9774d4ce137552488b7bae9a2541be68d36ba805e0cdc52b2eef536f3e902af129e29b891a8d103bc2e72bb615470b6125d62c472881d2e58d95d05b1336839a154a918404a105e32b85ff65d42796c35f10ec58636ddad69fa63f410fe96d2f46f57865c07aebd65a949fcd4c5b0118efd7955d5ff608038c064cfaee198da3997e3206f1be5a5f0e6c3b8c5209e0871587682f3eb517b6180cca4c441c4708226ac9b55252703effea4bd63a84b64ae41606ad2b9205f171dc66702f13cbe41c60c72089b7767182e55b4f96864030e9892478a00b406a56afdc4c04abfa2ecc2c321ca8fdb322fc9f58fe13473b34a618f4214b9ab1f2160ccc54fd913abb3a65c018fed177d662b8309190c177ee4cf1e9a7db7e0a1ca851a1a7e9a3e06719dc9d3e5f241816ebb88c60b22fc0bbf0514878912eaf5d5de3a20debd791493e1a9ba002f286d4468218f765da2e043f56d8dab3a579d2913d78190fca0dcefe2e05e69a148c77238f71f041274b37003b852dad7921e4e08c05556868be677f614722c1da321da28825fc33344cd2d8cb555fb87d6535302f647b48be694942986477751f6e8fbb3d30b8040b08bd024b3055c1dc4b30396db598f654cfb3dac9aae6ba871b28ef00fd05c51d7cf7642e4da99904081cabd5702ce6444b8392f445378f1977184b1b8122defa23be2827114e6a23fc9b9e08970260e4ea2f5338d80f01b6c590374d559edef182133a7eabb14e22197867b7b93f3d46ca7673c6de196412643c1db40d69efcdd1821bb4e191c38004cd3b977fd0047663c27804432541684d177bf9ef7a128b1ee7acd64c677a10c8daefa3c91b41fac4f107fd9fe2f107dc0a6aa48ab2dec321abad0a4d4db822be4e9d7df81b838521090c653f29e1428f34c4e61a6336980b86750b69a5f6b1077785ecd58dc437fcefe38312389e5784c83757a6d63c87e0d989f55f060a9e7e8e915904150f0efa448c1192e104590db9f810bf4c4dbd7a718bf72f81fd5022282bef6a4cf08e8cce00804603f073cf290c3f0a6f3346a5817c08745c7dc33c701b76a33a04a4c69d4ca1eaaeb2af286b9cfcccdd79b96a67d635b10591aa495b0b6838ed2ffeeffae430f6a754794a107044db5ac68b4b5d1db6c23076332d2fe907f90bf36b8e2b1fc184240037403bab1208cc40d5d22e3dff78c11741bfe2aed07b729b2c5b11abffce792b9d885898009eaf4dde6fdf8d4e688fb3ec896dd995c44e7ba9b8c976fb947fcca8fa206f430727ea615cb53725510ee00643520c173c56cdddeec886dbeeda5790d30e4bc3a955c24d1a318363b6f3ecce43f9b691b606fc8fd4445bb16161b047c189fc1d474abdd82c439f9b013c23b363d8b004c727cd4bdd83cfb092d0540646fb61beb1eb8abaa16b9ae75ac34e65958f23a69adf12e5cba12b5403ad919bcaf462a05c609cfbb15f34ccdf9a9ac61c85b7cabecb0de7719e037a8a6996e9793987ad2da3f263a120d8e460c91d86611178fa7772fc6e1bf781c9fe449b0e905157dc38d7e30e8411e306bde46df68803f1c88d6beb9ceb46cab3d75e1ac54e625c9c29f341fdc2ee908f3f4b90f85c3293e75c10f0ea29b4edb97c8ba30753ee18f6dccc2ae7e3d4458b057e273fe89df7eea3ea64d33abc1d74162e2fb8020be4b398a2cf5a1f2751db4f2cf0fd78b1730a10b214b846697a5e4b1aea56f767acbc29578412b52eb58666c4082b8c734ba21035fef28bef2e53be9925507fc44f064279a2bcd2657735825b139d64c6195b035f5f21ea72106de04e45fe20bbbd35caebef791c84cea7486bd85656e7a7653b30a5cfa1bbfcba78d5d2a0882b91da0bb8ab736ab807cf37695c75cafdbe4b5e8657144b68923221533fee39c5ac5eaced58b823c22af5e03d20e9a29d325345a21a91f5cd41a59ee8adb2090f87a54995c2ba759902c13e5a410e6c25e415ed1c4f35a68990aeba7773b69ff68590fce3ff77e4090bebc8bebff96ca77888555433b48997abdcc9ede2d32d67f64cd3406e448aed2ad92b785508c3cf0b4ef0aaf73a4fab39f742d7c0533dde62148fef490607888e860b8be9d562d676380b2dac465fc166aca6326d5d601f90caf4ba78ed1a7ecae454f267c260340129cf4e62e3b698fd666d871f501a0026361db5a0192ad8e650cfd8ad654d1e1bd60b52414e405ac3fe8c80503f77093990114c7e4fcb69e5d78324774057a9054bb4de2b2985fb8472cbbd26d44318ab7541a49d1b541f82e20107c700865af937d7156436678bc58c621b976ab157ad8419765406d1cc04b02da0cccef1c8691b728c945124bdf7323c678714cae31a525919d795ae78aa773f7a0a34b738726007eec814043d16063294f4a8ec1a3bc4a88b291d49d8410314452d8ec472372990009cab47018d40951ed6ba17357cf4e29e194bb93bdc615120fa4cfab4cd9ad1b990c2e363bdc3fb511ec8e1dda81bf9529dfa3224f538d593ca3a943e4a09e12e323fe91bbbcdc3c770cc54953beab73b49a4f5ee23520b8ebdeb2cc8fb4a5170c051d55776c5bb486576e2facc36e012d41a0741b6f8ec8ee28e97eb135637131d38cf0ab496ad204bb481f723700dce743b4914ca25d81faa143f4e027b9e091c9e41f7c4a28b63dad8b1c1858540d7572466076a0ab47a122d6657eb5f7047b536e0c08a7f3d3f5a68f29e9d7f915abf16217310dc5b2be912dd0549316a7d892e7bed4018e074d43f697d57bf052980c3967b80fcd7cca63490df64189a06bf09c30dfc92f76b28537bda3ef153303318573c050a3d9c85c0f1a6126d42c77b2c351838e1f72a871271bd717b5fcf066d8246b18653ff59cc59ff442c0e921f225066692e9e22f8f14055abbd5cd241592e43284f7817b65dfef42b71cfebf3db404c95b3e2a963f011409d14c4bf609847d411c50bf1dcea1299bee69c7ca38c17920cad6d545ea4ce5d6f430f73efdd06d2a8890c9aa64ab741431419cea543c862d187eb08f035ced5e5479a43e061961eb6397826f54fe08c38ddb6243bb310f6676da77fe997cdf34d73b9b62740efc1ed37b254838f7f4dd3d276c3bfa2696f04e1bd98ba32e0e73ca8d164590e3bb7f12e2aac4a568970e21bf84eb6991c56000ed5fe78a8e1b036462026e0a4432030a0dbe2976b05fe0fe681c9356199fbcc944386484673fe046ba3533ad9185c4793a6d3d944692c2fe029f8cb8f5b02bc7a2f701d9c9fb3635eeb9cb39d283b838003c2ac5f730bcc27e1a275bcc40aa94cf4e871cf25a5d7ebf6e0463869067e9758e95650d9ba299e070d67072344cfb737caeeb763cb4845127176e98901d225a6c1842777f3e81f3b9333113c3496375031d9e94532c845b0a0d74ae86ee85cb3931abc11f01da1a2d549a547a7505259dfa9a7b81c8b839db932bc2681021dc410ac843e50d54d8db0553726172644b7501a4af0f3088816e64b600e618647604cd4678e2f62d5d14ef733f62f602378c03ac72908289da19449fa36c75fdfb5b2362b57fd1a690a5a2c435a96b6fc021c622a324f1012030a4bb379cedf1bdaf79b5d75f42c7b87e6f36335fffbd06fd5215692347d638aecc084f145da8ad7f42853873311a55dd827d1fb4c4f33d7523deac8c2435d3aace5c82fa2254ffab4c27959b9b0d0f2a40da44cba55f3335993294de2cb176d2722bd67be89fe00f58f0a0b1c8ef12b5768707e4cad47d62f9cf00039196f3e6105ca1c3c3de4f6a3564db344be1bf23234fb3d9fae17ef5fd37837fc54e2186f095594edac4597ccfb2a58839aba71f3b6537b621647d1fc176464eb5de8988ca588d5e47b193bc97a0d4a1cc7e6720fb35d5634cbe4e7bdbb85d9d4fc4e09b64e43323e1e12d0a8200e667bf57276812e4f0acd2442d0b9602bc4c2bd80351e5eff7a76243d33edf76063330c73ca84f8dc556083c95da0d13a3e86136da988c067d5893cbb9233bad43e1221396d856bb0e519b3e8afc460e3d3c4df3f34b863ca36c5a3addc3befc0be25a55de1a55f523716ea4d3973296a7bada9b29b23d0b28f009fdb1ed35ea6f4175369f0bf70e790b5b46c6297cfab898833c9203931b2f81e76a4dda48402022f470c03b8b08dc310060d902b93fadca121ecd19f0d5f81bacf4450a33a1c75934aaa144be79687d302620877b2496480013406743303c693284d8c4b8dade76e84ed0c7c9f3903c5afe01b1f10adac3b0825c4cb77eff727ec6c604761c814cd3fdd239d006ed877538e93b0b55e6c0dffed87fa886c35556c12432bef7f6f418481a4cab5c367bf22726723d457cdb9d2ff957678e9c5f21a9a92c7fed98aa9319068884e513c0cdb1334e7198fc2ab5dd03c90e46575e72b6232f4145797ea1c0f207139a00000000000000000000000000000000000000000000000000000005080a10191c'
const canonicalHex =
  '4455544956412d53454e54494e454c2d434f4d4d414e442d56320a666978747572652d6b65790a636f6d6d616e642d610a74656e616e742d610a61737365742d610a656e726f6c6c6d656e742d610a6163746f722d610a6772616e742d610a617070726f76616c2d610a686f73745f6669726577616c6c0a310a353066336361333031373036353936663866303861663736663262356235306365386134343535306665363061666462316330376431636135303031303337310a313030300a313330300a'
const commandDigest = '65027d7bb8ee57140f9af28665529e786dc22781aa2ca10b60a20ebb410d251b'

const hex = (bytes: Uint8Array) =>
  Array.from(bytes).map((byte) => byte.toString(16).padStart(2, '0')).join('')
const verify = (
  now = 1100,
  value: unknown = envelope,
  key = publicKey,
  sig = signature,
  body = payload,
) => verifyCommandSignature(value, body, sig, key, now)

describe('managed command canonical verifier', () => {
  it('verifies the fixed cross-runtime hybrid Ed25519 + ML-DSA-65 vector and command digest', async () => {
    const verified = await verify()
    expect(verified).not.toBeNull()
    expect(hex(verified!.canonical)).toBe(canonicalHex)
    expect(verified!.commandDigest).toBe(commandDigest)
  })

  it('canonicalizes fields in schema order, not object insertion order', () => {
    const reversed = Object.fromEntries(Object.entries(envelope).reverse())
    expect(hex(canonicalCommand(reversed)!)).toBe(canonicalHex)
  })

  it('rejects tampering with every signed field', async () => {
    const changed: Record<string, string> = {
      key_id: 'key-b',
      command_id: 'command-b',
      tenant_id: 'tenant-b',
      asset_id: 'asset-b',
      enrollment_id: 'enrollment-b',
      actor_id: 'actor-b',
      grant_id: 'grant-b',
      approval_id: 'approval-b',
      capability: 'disk_encryption',
      policy_version: '2',
      parameters_sha256: 'a'.repeat(64),
      issued_at: '1001',
      expires_at: '1299',
    }
    for (const field of COMMAND_FIELDS) {
      expect(await verify(1100, { ...envelope, [field]: changed[field] })).toBeNull()
    }
  })

  it('rejects a wrong payload, key or signature', async () => {
    expect(await verify(1100, envelope, publicKey, signature, new TextEncoder().encode('modified')))
      .toBeNull()
    expect(await verify(1100, envelope, '02'.repeat(1984))).toBeNull()
    expect(await verify(1100, envelope, publicKey, `0${signature.slice(1)}`)).toBeNull()
    expect(await verify(1100, envelope, publicKey, signature.slice(0, -2))).toBeNull()
  })

  it('uses a half-open integer freshness interval', async () => {
    for (const now of [999, 1300, 1301, Number.NaN, 1000.5]) {
      expect(await verify(now)).toBeNull()
    }
    expect(await verify(1000)).not.toBeNull()
    expect(await verify(1299)).not.toBeNull()
  })

  it('rejects schema ambiguity, non-ASCII separators and excess lifetime', () => {
    const invalid = [
      { tenant_id: 'tenant\nother' },
      { tenant_id: 'tenant\n' },
      { tenant_id: 'é' },
      { policy_version: '01' },
      { policy_version: 1 },
      { expires_at: '1301' },
      { expires_at: '1000' },
      { capability: 'unknown' },
      { extra: 'field' },
    ]
    for (const change of invalid) {
      expect(parseCommandEnvelope({ ...envelope, ...change })).toBeNull()
    }
    const missing = { ...envelope, grant_id: undefined } as Record<string, unknown>
    delete missing.grant_id
    expect(parseCommandEnvelope(missing)).toBeNull()
    expect(parseCommandEnvelope(null)).toBeNull()
    expect(parseCommandEnvelope([])).toBeNull()
  })

  it('fails closed when either hybrid half is stripped or swapped', async () => {
    // The ADR-0039 property: Ed25519-only or ML-DSA-only material is never
    // enough, even when the surviving half is itself valid.
    const edOnlyKey = publicKey.slice(0, 64)
    const mlOnlyKey = publicKey.slice(64)
    const edOnlySig = signature.slice(0, 128)
    const mlOnlySig = signature.slice(128)
    expect(await verify(1100, envelope, edOnlyKey)).toBeNull()
    expect(await verify(1100, envelope, mlOnlyKey)).toBeNull()
    expect(await verify(1100, envelope, publicKey, edOnlySig)).toBeNull()
    expect(await verify(1100, envelope, publicKey, mlOnlySig)).toBeNull()
    // Both halves present but the ML-DSA half corrupted: fails closed.
    const corrupted = signature.slice(0, 128) + '0' + signature.slice(129)
    expect(await verify(1100, envelope, publicKey, corrupted)).toBeNull()
    // Both halves present but the Ed25519 half corrupted: fails closed.
    const corruptedEd = '0' + signature.slice(1, 128) + signature.slice(128)
    expect(await verify(1100, envelope, publicKey, corruptedEd)).toBeNull()
  })

  it('rejects malformed public keys, signatures and payload carriers', async () => {
    expect(await verify(1100, envelope, 'zz')).toBeNull()
    expect(await verify(1100, envelope, publicKey, 'zz')).toBeNull()
    expect(await verifyCommandSignature(envelope, payload.buffer, signature, publicKey, 1100))
      .toBeNull()
  })

  it('signature verification alone is not replay protection', async () => {
    expect(await verify()).not.toBeNull()
    expect(await verify()).not.toBeNull()
  })
})
