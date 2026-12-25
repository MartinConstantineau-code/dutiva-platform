import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  canonicalEnrollmentRotation,
  enrollmentRotationIsFresh,
  verifyEnrollmentRotationSignatures,
} from './managedEnrollmentRotation.ts'
import {
  createManagedEnrollmentRotationHandler,
  handleManagedEnrollmentRotation,
  type ManagedEnrollmentRotationDeps,
} from './managedEnrollmentRotationEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const asset = '00000000-0000-0000-0000-000000000002'
const enrollment = '00000000-0000-0000-0000-000000000003'
const invitation = '00000000-0000-0000-0000-000000000004'
const rotation = '00000000-0000-0000-0000-000000000501'
const token = 'a'.repeat(64)
const tokenDigest = 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb'
const oldPublicKeyHex =
  '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d93cc29bfe3d20ee757208474ae627c6558d3f6428c902963893098f4dd7be4989fd845238ab37b5f06ec71b56970868012a8254a9723baaa5cf32a8bb9c56d28daf1097b8a4b82346b4cfc21904b497d0421fdc81a3e381b51845e5d3a002e8df9bb4b16112cd2bd7052866af3c57ecb101864eda4b6a19ede19e635274a04c52238e90e4e847bd36ef9d8a2a25883185fbe21e1ea97fd268778d69e6eaa0e3a1c910c9d280ff452b49b6514fd8cfe8fd39fc8bde630d7fd0ee1baea6f54602743fae3681da5cd6fbe9255049f475ca910946c379f69ae894bab8b93603b7382f96ddbfd291c77eb581edc0dc0d1bdd4c75449c523e8b4ba2269835c161edd827f733ade20428ad334546dfa8e40d41c8437e30a6a1e00e229330b9e5d17f41b37fb362f7ee15b4c4786bd9abb77431d33856da38746bc9379b1aa0251ba6616034175af9cf564bace07938f8f98fa9d69f38da6767450ceee84ad48de572b9b3e61806a1bf6f5a02d0234d02593301cb4e818194480a767206994b4984f1e5b23df8867c1aa6fe1d782b7c828675574d36978ab696aadd78947e3446e484faf3d97157cd3961358369fe65944223ba96daf467ba6237951576cfce3ef0846426f099a27effc5542096bd7c5320fc3ffc4346d39ba09e12b4bfb2ba5e145892bc5e8dd5519841c41933245f1930c1bd2a2bcc0687f4d6138f49d345b897efc71062032330cf5aaa9e97e891f1ef9b84f4813b53206c42ee34211582621bfe7b4255e54898cf680e14212696d5c0a6d3480cdefa1ad9b125bcc5e1f645bd992c4627e042861c5d7267f79eb0776ce2aa849c2b5e42a4d0f5353fcaea2289d880ee634efc8e1ca1a2d075e77459b909a7042e517cd34c1341d5132b7e90f3b0709f8fca253da219cb2ad4d1b4fa0431c55a24bd0eda3abad7aa4699f326dfc1bdd3eeeaac9a17d5ba46d94a9ab83f1271dd41d0d5c45eef4e30b69bac7d09d4fc729fd6099e85c858fa3f2cdb9d0345c5cb53e73c6ce016e998568e5979f2498d5513ba67c79d146963cd92e6deec8f038402071915b3d8d94af14dd5580f8960965cabeb0d5b86e5c0cdde17e396bffddcd41cc51b7458650117b4e49fa5e76bbaa1abd089bde0626eb44a325c38c15604a43d1019af8783d116092b29d4dbe283621145f8c04f50e6f8fdf507b5bf74405ec2cb19fb8890fc35b58c5e9902f869d613ef58dc7657fc9251d16207c8aea6a26e303631c299323f809cc352573f1218873c7cf0aef1c74edc9dfb574047d11eb6b77594664824b354007be6579eff81bed50194c92c66cbe0bb1001252336f0b5254b0a59ea55cb85fda5b132f126fda4c146e575c21f28ba7c37734a07f27110bdb709c97231491b3bad5f3f73c52569e525e7ec99d14c349170f24c0fbc45c36937062ab7e86e0ad67c9427b8a1482b4defd5b97d09f7b623a492ba4caf3766267059fed9ff25a0847c7acafe502f438a8f7ff3411a393c877849d683c5b1976a1d20b3fcf27f2b5413651443cb5008462b9e65e42a715409a0e46eeac820b5e0057991231fa5f1d11cace2f547117507fbb965bc42e39459e6fdf5b14ff5559c1193d5e5e1cdd88f0bb53d023aeaa030c2d8bb413d3af08c1a3dcdf2aff61e979b11b30f0f55647100c450787b47672f4af34f3952fab67afb1f763d6b72c9c5b5528ea93dbb4214ae63d8d6ac7dc6cc6053cf89a659ae04d918a96b4e25a275b65fdb5dc2f8afcaa1e779a9490ce10b4fa3914bf3870cd7c510c4690e61ef89ce1fa3fba1b703aa8e73cafcb6db59e40b39678a47d781812dc23d603d055da65603177081aefd2c7246886d6b4831f5bcf89b1ecfd207248ff2334f65efb0d143af85843bd5d66d78cd2e38541657e56e21e99b8f54f6edd32a68428863e0f136875b87a8415116a026ccb84768e2405f7e37d200a383b348a695312c9291cd295424cbd7ca08e2d5065778f14ba7d339113c181cfc184885623f76dbfd76b6ba0e1a5590b2c323f51e2c60d40ab758dea7a46b92cc347cbe95eea05300f797053fb2f59cdd60808fb2c96900d03aab5141e00e5325defbac82861734c51f572facaf9aa57bcb18073e6e04cae2df11a5b198a7baf0d37d0a69594836a6c785b11363f72bf604c08bd732c241377b257644628148e8b83837b8ffed8989a685fc919080d9a61d4847e81982e3781937ca1ccfea68fc148e127422266d91606f7f71c5227a7f9ca31579d719603385b1a6b9a97ba5b35ba6653a2787a1da5f59d62fe1324c7cb0bd0cc5892bfd41612cf056a448edf374ee64a1761268b98843bce5c2f43270ac3557737400f50bbc373204051b2c00b0931b9cdc32210fd5d548e3c6e52efb166585299d7d8a637e5512a5821eed4561f01cfe29d4b794a1525374f54ce1f72aa9802725efcf9f5534da3a5d30bce07c231a05cdc6d8afa769e3f5670734f19dba1c0c18dac27ac44a37db431f332896584d90ebcbd883bb7ab0eaa0482a11554d07182bdc46f3cf84f9cb104d81c46fe922f3015738b91f387ac5fcbaa293d7e7b45e530a5812de2f9bb54bc335e7e32921c57789bb02bac798d587a30902528e50801bde312ed5a97c7499622b52526dbb83332e1795e5cb70aabaa6b345a59bc2007098f8b3e064f3eff46018ab0b2910d065d05f788f8d26bd025642cf8270ea4fc6ec3fcb648fdadaecb954f573f124aef32baed7477fa7cc1b0d878c20ac49d149dee'
const oldKeyFingerprint = '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec'
const newPublicKeyHex =
  '91a28a0b74381593a4d9469579208926afc8ad82c8839b7644359b9eba9a4b3a633be85acb5325067a43d23d77ad196e7b8e69473b72b8374a6443b1380afab1d3bbc0170e94244379625c1d4715f727792c7ef96c45a321947cb3b9838ac722c93eea05c225e09cb80c9b8c4ad1c25064be17175c00934eb467d6ee7f2ae6749106efa2732fa009582116277f949e99e647f58325b722bedf2e397d076fad6decb149720879b29e52bd9c9313ffe544ae5c037063dac226fbec37e5cda0fd8df16a1faf34f473e9dd4045f9fe8a0233c64d450d2d894bb8c3617f86dcaea368a94997c4dce97818e624b309d31ec3b74546347fef2b608d1544b2034eb8c72dd6fd44c4d7acb4d838e7e24396f3b156640b4ad439ce690f4883bac940b8dc2cae9081c8a6dd2078e8fc8699c1cfd2a1b8020e7c4fae4e046d083719a9506d3723937c78bed18758bd8a2352f4ee8d0a4df7f9950d8760db2e36921c8107578a54dfb8cf2a03ac6be74d50853c73abdc1714f5c514c7d6495176853a0cbf09220d1e28bf70047e829f1cf4b64097a5e36ea1132d7d502f6576b34251ff68eb80556322c7fe2fae9f1c73898eb9ebb3096e387a5e2bb22ef6b7ad186c3393b2cef46bf60d84794d2c8980a4d9a3846633fac556117fcd55a556b0940cd68b1edde8ddb2c9a85fe2042a27648bd667ee47daf1fa0d4c1dd19a2c121ac04c51d864a35059ec5f26a5cdcc37c940efa14d4ba8b592329fefea6bc13343eb840d3d49381dbc71c733ce36637a531b619a224bbda0d5387ec0cb7573e616b57f0c5c079591b053a2aa85570e3a452cef2c4a84ff606b10bbf53f4cf8748dde6a5a19b170645a1e1ae9b6ec68a8d528f9d96609d7a433e2ba5f0ceb9391617e3b420bb6ab8c66afb1b105a11246d938a57a07720d2161ca88c8b27391e8df8dcc6c5d850c2468d27d0738a7d6bc7e17303758feaaa8096423a56d548cd6c87c2d5bb0e916ee754a5e7492efc78af02826f3682e89e0ad44b5b52a0f6f4288f4c44e64792338bea905ccb20dd11b009f5063a7ef71f4f99d3cdcca52ff12ca6c03cc9fc80d443dbe42b86b2453bf0b1bc1e60d97c6d130a00aed55011b8df44dcc2f7397aed7b10e36a1e71a553c4cfc7bdc173bc31693ec90ccfb30f4cfc1ce0d109e04d25eddad4ebcf312bd6263d1ee1599f1dbceb26de61dfccd090d752660ab2791407a7887067297c533fd7e0bf438613d9e2f17a4feb94ef0aba519fc3abe0202a7814185704c19d6e67da82c35cea1f046a700635c7fb68802c5c21ff43e7ea7efecb9a43add926783c825c169d9cfa3a4243d6fee46888203bc6b6d82dfaffe6fc264da609c5ec2108302a87531e1978827a16ac4a23771a3329ee38fd4d76af47e87085b99c0c63819db2624b95f0e5ee0cfea7bc16db6d24c2d369f533ae00a64586982ad7fb97ae4ef4a71b6fcc3fa0550008b02526c1d1924fffd448d3164226d4f740d2f01bbb8a1ab3dca9451c36a0fa9680b774ef407dbe0ea812bf2011d3877dcc4c060d2919cf3472e839bb61a395b772ed36a48b4499a2a5e42688e4b083057572daee9c1774a1bd76e1217e641d15376ab486a873c9314ff24a78a7c53e9f28e95d9997e91990cb8253bec0cfd28941ee0db3a08e5530462c964e18b082008ecb8579b0fb9ad1f0c6fef8ff817a1bf8f35192922d26e4a32fe4a24e3dc228b87b28446d44dd41212aadf9b4de7baa19cf434d445429bf9bc789a28282ccebd78ba72b37a736228b0879c0a655c4bcae6d00e8168367469a42fe7ded22ace7e05be8fbdbd1c99b517dc9b890129d30d5215c81b0eb91be208c83e269457dc2193527c233bd3e13aa60224f77326ff13f5a800e2147e0d4d6d3e071361394c356170c53d37683acd52e77ddbce1f73606371e4f93889dd1f4a0e2f1952e03e08afeea921906575ffa40395d268cbbc12d251c9a277f3bb27fb4d4145e16d831be256d8e35c8ad4a8ebf4691a60c5e1679a83cd3f90530e97f742be05abf56c88e7356fb83db64ff3c4ddd4c6ce6b8bacd350e1dbb4faf658a2a50b6b04422eedca368f23b0936d2326d5f4271fb618d2f756ff8384d4474704bccc89d96ea29884d6395c865b0d7309e2230667968ce2b135f329bdc93e67f5998d0efa80b9b3bf2e939ad001a05ca51cf433b15f6745316fc8230023a57f4f3de810d652f0e66590c2ff43ed3365e8ecd1a60c6c3d5fe339f647d0e8d88bcd8280f1e2cfa0d5e6c4b74af6cd6db88c6aa59e9a2ca6206ce22edfe81af4d09646bfd1ad68075355a50f5178e776070c251d4a6406968b777b1f2bce82172325e16efd1c9b081a8a8e04eb91cb949052ebded6e9afaae5030a87cd60a4c832b615240d4bbb2afe336f01380ce747ec3bd8b84857b1e4944989bbf7c2d3f791211282eada551dc2e76128316cd24a49f53e8c0f2a229cf8e9e2efd509568ed7e49c8104c741099293cb85ba0af2aead153b35a61fc6494fc9edc21e7c77c1c994b5d742db4ff9cb7690b53f004e8c8feb8a3832a27177b0db93fa6cf1b996f454ec8bc8a05bbcba135dca71b5d0048a28ff51b6b5132ae428d7b0d9ea1557809692a3b1ddd11b5088b74fd18d5918fc63ea7c134a96fc73fd61c2f189ff4b62581db6bd2f32debe84811699d67a0dfce96a470da3392a78950c0c0e4b0500edea4c05c24ae0d15a96f3e7b01aa4d58e25c193fb2edadb0d9376e586333f11942f94aa1ddf5f416f8cb02df86683808b8adb0997a83f5933f298aa25e53276df283ad1'
const newKeyFingerprint = 'f511ccdfe49bfa6be336a39cefad843780b6516e45ef12c123cf2b1e8f468392'
const oldSignatureHex =
  'c3580b29b0b7ab3113418a5f6809ac8721a14ab2574e41475f9b0d017f267aeabb705f7c2329db33024a26201d9c30c6ed3c8a29893407ba6b577779dd758d068f63f55e1fb5f9ac1bdd5af458daf4487b9defec8240f61693a05618760d0ff1e79feae2f1fd5f856312e5f01aafe0eaceb9c42cfde29fcb4f38a7078d5cd5934acbf9a12a6044f753d72542b616afe309d5410218184a18a7d6308c13dd10908be90d2ec235ed2a2450a674342e0d8b12489665ad720be32441fd76eca3947085e7fd7dacb91ed889d0c8edcc9b9d1d95d1b911b4341eb0dffc9eda759707320ffedf70a3ca584ffdf1b37b9bc036290d6282eaa21117481c4f029256573c4f655eb0d819c7a8beb65df733143a52f90a7a434b81977af63febbb11171feda22e31f1e600a5768914c73bec79de2d0d15fd824a990a9edab4c3b9f5d53d245839a98b562d823a7abf111c3a834e9c44312423564f91e7d254ccf6cb2c7f32bfd5de675e070f1cd1ba376162b2631fc8ca06a20c489fb97b66b4e8475052eda52d9cfb5c0fc8f6a903e90ee2ddee5686ff7712f01229eb37600c68f9f395fea785d82c0c7ce54bed9ac80946644636f3c0a8dadde4b0284d1ceed5efb6d4c06ce5c091feb2ef276d2979eb657b67d4fd91896226cc6557f5064c12b5d9a27b4fee0bf792040ac23f059cd9b78e00f310c7c9adfb6923c53a682ece644062d3414dc08cb97d096adfe24787f36ea77327c45ef0c63ab4c7ef47e1428cb2b73a6995e0b232a598ffae8f5a759474a60bc51805ca5ac9c539da92d100b1089754c0dcae9074c739d1dae871ed420373f9e309b5a5c7921e234726383475a53ef03882c335bc14b28d5a3032cd45444ec6115f5a2105f44e8fe990bf517efad7f436c4c00500567f995e001b9fea25cb4f6e8bfd306d58a6acfdf0f252f19fc2173418be98a3d49d5561ab323020601760ea91badcc24efda8aa3fb655f2c3ff978abe4da1a383506b3a29f8559e993a44af34bd666e10f2e10819e05c7e90c1d9a17e4c71c01f9ce927b3ae7c1b65378ff7123d4065fd247fea203f76940fb7a58e33b5d01ce030de71c427c36d140137566fa0fa479f56181fb720e0e10e562bfc25de01f8151b23ad0a89f8de1a3f8afee3abc3ac9cf44013433ab79573913d1bedb5565e78d3be2b029cea166540a558cca3c2ef4b7383d8d7fc1c15920596db3cbf1747084aaa5a5221ba00a75aaf4f6eaf52de2330830e65bda40a57e8e98374d19dce514197e9dc97e6a694382ef89463388a9735f32533e451731b34c332d8f9c47d6045ffba2d713642903f33504a448abed990bca28823433e6a2c37ccea58944a0d72ac6f3cf2b8488a67db6c259ada9cd3fe13e39d826fe8d820cbdc54a6ac63527d996c83ba66c50667b68b4ac24a0a88b3551fe4bca3989d1a32fd3a61e893d5b7a52870e9ab3a739081b861962c3ff9665e7f203f62c04486f07dcfd980ef9378e971b76f8aa0a86904c8e2fdd4f6876c8e164c046d418e0d6b1ce24220351fad038e56d583739c65dc09e613a2fca38f19914d2d669f12be61b29e73a2a5dd37460ace4cb36c6fa653bef9c16d72ed4fe56f4fc92c68ced9d9d52282db956048b305d626d6702732265c67f54fa3114ab36341b0e09198606526f8d33f70019989bd9ee4a60a116c741691c61c742856784b308838715ac7adb70bc297dc9ec8ba05cffa0aa5f6d35322b73b192a45a480626942d5035d02d2991e1ad7eeebd714c916ba940ca81aa22f23c24e6ffc13bfbb8aa1a6ab249eeb3d764d88087f1538e121ccbabd19ea75eb7e020d35657940ed2310e3e6cf687cd79c803c772a631754861d0ff677b1c39bfb3517092b0636eba1959972674f6981142c8c9692ee495a4e03d85b53f68158041cc098afe059e66616a5efc22016520b81098b4f96a28a0afb93a2a0715ccececc4e941decdcf4897bdd920a3a4f9618d233718aa9a4309abe82d2cbc54eafc87a82c3f01235182adc5c9281a1ae8d90fd7ede3d11dfac5c842be702682bd8f86f4dbb9fe65697ccf9d168f71387e3c69d3638a78e439b41ee92c35a1ef60f96aa82c7f52683a2b15bc652e8bb598107900f7283d42cb97d9370df55696c4788600c16bb3ae988d1d32d79b22ea25777096a798fb0ecaf0339037a1614b7be39f9a28158441c15b66463abf03fd2dc3b3d3c65234dec1dcf7da0842aee0cf01131a06a98b76a69d02e49f000f3b94e7094ff782be11d2674047df0d64ffa42c49b4604db9a8be48bd02b965f00b1e4045084a8f527682d3e7248c1fb91388f28d6e67c340c8238de4530d6c55f1fa9483ca12930b677c951cc2acb07558e09db91b8c74dc88a44d0bcbfba687766ecfa70134a072cf17e2ab105f4876b1cf5c0fd20fd30390b09a9991ad96b05ebf5dd7e86962726b30e7e65daaff70d0b71950895ef695d4ae5c0defd52824970a3b1bba2cb814807110ba9d5ac9f84e1c8f91cccecee129151132adeb802043eae88db970234a06286c1db1e21e6ffc3aed92fe082e353920594dce1f9fbb793db09f84e45f980afb645e7e056aab36b2070c8bc9b3ddf5e43f21659483cf01a6102e6e68740d72e2392433ecd3383d32fb468b05e63e7a0d0dd7c3e5f501b55b6e6309ff56b6b160d5aad04b864aef6d89b3ba344aa43c2292523f16cd7e34b6b5dc5fba4460ee6407b3823d6d41239a60c3335f59e750019b59d084a425e805d31247e609c70f61594c06a4daabaeb8b137d9b54621a54fd5221541b2ec2bbb58a4299b35e906fdbfe403109badcacd4ca4ccab0c071d491da82a9af42c6cf8c487fe0772e26b0809c9b496ddf7fbd2edc869534a967c92666c7130d2110414680fde2838b994cc9ccfcb9233a19b1a3b5018da00ccf4482ca425cf3cb4c1e49c6a632f250bcdd8c06eaa65dfe7d3573d7e775b8239c25bd30ab091c870682a9a406783144a2d12c1f40c1fab21b3c4189bb9c69bb89776d039896907a1b5c4c39b07c3c9741571cd0ebdb690ac9f0c4f94e9c333b99f98ef43fcaa472b13fb0635ba20f07265c33f0c7bc69e054304350237d3aa806796d0bb862b75c83dbabc73f5e811b9d9f367293beabba30016d441c787cf26d093c9102a8b6b0bc0d7a4abeebfaec79cfc44da54549bd1fd3968415145a75405ffe66abd875309d25dcf8b24d8fbb882df0f678dcfb7e5a655cee62e409466d20fcf3ac81d2fcf77e8446bfbdec24779c5076c124b5987a84cdbef524208364701379e40aec5d1eef105f6234f02d2ca5917ac297ea7d58bf408bf449f759892239c4f9c2002cd02ea90a9483751df898121a9c80ca0c0dda1135d2f305bc67b03810a20583652af668383b7c098174216111cafc6de8e1cdae7c30362d5a69637199332e022410cc634d0e450e23551d6302575789135c55845fdbb2d3c0c5bf391d9ab23c1c9bc5d84323fe3c6495511f08e1db857c49d48656001640b15da92287532eedcecf69f5bb5b4e8e8234e36e80d4f25b630be64ecaf31c71e3a45c584fc1669a656f29dafbe96e313efb4ce44b7fb919c963cd0d52d362cbae9ab09dbefc97e97e28562d9e1a22e78078fa05b271374b2032c489786dac448e6b77e88ae82da9d27979d64fdc797203e0d1956b85eff2f13ae5dae265f32a609d8b0ab9b737c863147e031674a9347f044a54bdd8f75cccec33b11cd91db3239bc1c2ff9cf3bbcee12ef229a3a1891972b423ce5d99300054bfbf2f031ed4a69c25cb07c8120a757540f9ee47702f451a560a6e5f9b0eeabeec2582bd9a308409b1bd146ade959f5982d2ef242715b274ecad71cc5fec0e6ae56f580481a990c8be9061402e6bf54a4e4b1ebda53bd62e0e99b78502785bf283125180a9192417bbb644fd9e5e115a11623bf3ec4983a7c109aad0dede9624a6707b5d352fe28f47d699132cd35c68542ed1ec7101068a36c278b149068e1d0d19414f8b1903242753b4711f37750c397edc3ac96c21ea906c941046bcc93668b8e1e654688f92f3a5772af4a11ef2356297559674c56cea32c484eef79428cc2baa93e98dac7f84bbbfdbdef8e6918ef562225a591324f07772883589cffff1abecbb21494a96f5922891660b0d618169da44fd67f40150f55c9e18cede18978dac24ed2eb6e782c3f72b813ec34129f0085d46ee7f9d525ddcfc760793b3bc57a06797151b4f70bd28ba4c3f5e3e397ce869ff633d4f27bb289313caf7a6c33cbbb193c1808327417311979f6dd89c81cc4415e3f5f46541db60b71e6592415d33446b9af809ab0e7af90de64f8e7c78c1ba458f94bc536356e72d10b5bdffa9e7eb9bbc55a92419238bd21a8f033c4230652cc29b4a43ebcb944e3456085ee8fd9a624a8c46686fc8c1df7da202f56966c4399baefdaa1e0eb7e963604bc1c4dabcf892aa73067659bb45f6b3f3d44ccaa28b363eab7e26d90147b51c1dc2265d37def03b503813714946874abd57496b30bef5a7ac9f50efebddff0c5f5d86dc2ed8750b07a8a1fc357474d5c850cd826f733cb70610d02a46fbae416969f2710ae8f86c34199d86adf2407145383813c06e6c87305af23f441dd8d992fba3392a5269f6136a363b3b96ad0db1133cb1f7ecb35640a830e662f970ac21d5e60335536d81b9c4cacbd2db09213c516584a9c1c6de031b27285f6ad7f10a546b7f99cde1fb14202654bdce1ccce30000000000000000000b151d252b2e'
const newSignatureHex =
  '88965088a017a75a3b865ac4429eb7d49dbfad66f00341538943e0f979ab65ef6ae3db04bfe76ac3f6ab96b9045e3173fb1e694fb297dd558a324d97adb7a901e74422d34ba36fe66fcfe8999fe3eb259664a2deecf5d7884be4a590566a91e0de118879e367af8e484568a124e4a58fd04d2da946e1a95e80d0e04bd0339971775c738b33e006f4ba4ab4508ac9ce8839896f80e499010981a86aaea10c0d23580d71eb67067e40aaf209769da9d7a28105eb59a629d225be6f0f8d17415c0d6debc23706ae89183767f3837f81c92e969c39665694c6d0830ccac92e12869bc4e5e4e6d6ae0b409efaa50a904eb0b7565d9b010eacdddc72b820432a4b19b3a0ee7805296498f50c2a3024afde6d8e61d72b1b443a956793ad54b35400f7cda6131ca1b7307f29573913fcb3c61059c08977e2a7f7f3e39c5fd3c2319b9526f089a23de3c1079a4b102b1112c95a0bc89bac74ff94fb16e14220a1e3e8b6da8cb84710652e2d842590d6296ad87dce15c95f435dbb30ee1f7a1480d0a9debd5d9cd6eea4de5bdc0b57296cd5f9d53c9cf2126a2d20f863f03c2697a0cad4a6813fa6bcc0aa08c5e22f74b3169f71ad31c763e09ede53281e48d2560101c4d39449cca7f38bd059772d467e8a35dffa14ab2f073cd510f15aa559095c137a759bb94dbeed91c3544b482204c5049089f819a0c0820076543a942c1bacf554528924a43b75122c103ae3a5efaa57b399c5e508b347cd87789d67c06840d1f8bed7ebdd8c985b3e973662c546d536f659dfcc97ede5c156cb603b0436a2b59c66e3da8bf9336e65ee5e88fbbcef44f424f840a72caadb0d917fbed0fbd923c4571f2e1d7f420954b425d674d84e5b368f4da7e3ea204a991567be7758e78ddce6c32b5f709df7c05c7423e4463b8fead9a49a52baeceba9ce8225d913bacb8baff6bda17a0d45b5c8e0c7185710238d6e5b02c0c408d83b6d5dfa6889977eace29274ca51d9fc87ae86c54d9ab482d8009fb390ee12aeec96a6933a66cc75c4ba91c998af60d05b81824e84c88bef277c8e59e662e8008d60586e18186fa9becf59fe64723b421eb436d13832a5606b51407f4b691fec56d24b67e16d318370b9b25f58f2db5f2de3e55f3f4edf48ac560eaee857ca72d8995d3eea25d8f3fee75fc7e45b9633ac53b1da628f34730ee9afda8dc1655259af8c23c127447666268ad88b0cfc438c318c8ad82fe12ed58129e60d4576abea11816c6bb9ea616e836b31fad30e72d22f199eb1de06f4632455ce6146688247f46285d2f1d3e7067aa69baa76ed30bbb91b69f282ede9da7d12990aff74cd8008ef1f2c982409364bd9135fa364698d71205d9fdef13297bb797b66c843d2322dc410b44dfd010a55303dc551ca824e577dcd1e182dd8661d1ef52446471cd69882d6ba2667c2cb143aceb0b3eb01b9f66178d2b4dcca964b596c9321dc4173c1fc44d352aead8d6738dec01f2e4a59648fc2926449f8f5b86aef685713a2228a2f7a5915728acd10697ac9386397201d0802e2806c8e3acd133172d15d7c17d4bd31dd46450a6fd559325325de96204eeecc247aae360c563c0e3125b54dc81200ad7225579f24ae089eff7cf5b40f44bbd59e0e0bc28bf10a92966a7d28499fb5a1c7743d16aaf910419d802c095e71601993aa864fb9cec2644ba4ca444ceed0ad8d803d58d9e37464bfea451dce0b8496391da66e2ffebabd4eb595f4e0613cc079372427eb170937c82ca1994bd58fb547fed77639070fbb77805a19ec29ce842c04b3521c5f58144088bd863bf101f0cd3deca4a0ff6213e6d54da216509da2c686be4951dfbddf9715d966f54d2f54403950765a3d94c49526c37561a97781b26f97c3e38c8bffb416a56e61402cde2abbb860097d6c650fdc14ecf5a8903770c6fc10e89e37dc64a0ec48a7049d0e68057445190b2275f42a700f3c157fb0267728fb918cd2f29d05bbb972033dc75d92624c9f93fa6e28b942c2d87d8d406ed7c0751a48cefadbc2cda6ebc45bd660150b97ebc56630ad2754b6036746d356c3ded1013380a423c455770e0f7bba1c2a92ffe9360fa3d9ac62446e59c18f5b0aafd508e9e5718b4308ef5c22266a620ffcc8bd2b6d37f4e373a416782aaae8dd3733128860dad2c608a7a8c16c7969a3ccd43098a2b600ce6704f73b282ef33d19db4f34713050df654f3eb9977d508dacd539ca5463d7bad17bfe337baeba8bbbaed36b18d7dbf9c4291bfbed25fd2cd395ec6bcfddbbc700c3ca2e1df0a840835f2a744752db6502dd61d242e3f97e1f111fecfe2997d6cb819b1fa72983a16dac055634182a45c12772e17c9e9448591a3f7743e53fa49db69f65a36484bae7159782c5d174a745e3db46ce843bf2c6068e69fb2a88194de48854c0d2e922f4a386ee903fb496870ba2a36fc089ee0162ae66a5c2a9e1f60b3257530711be3cf33416b94e514902cc67982ac055def43e201448f83f6a02f82512d245430823d980f5e8c866fe87b563ce58d850ec377449229309714aed71fb6d05c29ee8e19ec6b6c2470bab914a846bfe6d0218e5be8d0f8c8611a6770dd155111b0bbb048eb9431284b9ec278100cf8c6e1bbb7088ac4411b6acc81af1d222107ecc9d37851a72a980ada313a7e7101f694eef022d0c59003a0673d2d6ee86194d4363a2be6c4ebef2dbe51bd55aee1b59ab3feaeb052bce6286513dbb7ba5ee21b87c0672fe8d6fac88b41451ac2c26d5ff52e4319e4ccfe945e2d6878e6a019a7ba43498ea0036df78c0116123800c3b4322c60d44bd7746a545e8db3809adc727070c7b34b8458a0dcb168435838b0d8a969551a3a0935f0297ba8080fd54fb0bfc3a7ea5cec6b4984feee6d04d7504e00d0ce3244230a06ce6aef468fbd9aa23a9147f25d8f4796126321be69b803ad0eafaeecdc2183c45c23bbb5cec2d7b6534f109ce0f1169906d421658144a0bcad9514baaf72420ba7c7a4f11a34373a23e9b5c98d9adf4c6e19c57b803cb231689af74d6e5e57bb36af2097c225d0fe0598eb5561806072be7cc0f5de25cd2fc72ee375d870e934c646333e25df12bb3ded48cd62ec340522449459b847c4195dc040fc3837496fb57734d2a67dbce554460c664c6f6fa6b08d97aaeb425297d064a7b468424582452b84869e12ea069a3a5bccb82f2732e5028da06100be529acde0416864a7246fe603704193c99fcf52915252b55c69488cc1c53ffd4027bcab46eb512987e4e92fd43df2ce533df858d3d3e6e27763a49ad80f869acebf29d43ff6df4f57bff4716ddc0a1bd5807d31472446a1573b00295b98d30bf23a3cc479739ba18b4d5f5670225662ceba2c6fb60ed010a5e8006e150f18f9b72cd3cb9ca2a9b2c8137719964a19580806e3088cbd0faaf720217972a3de9adc43ca8d5b7ae5df86c9f2a4b8d53cd2b28acbc2aeefb6630d5126a5091be77be6929e9d19aaac27e02d3eab2b8de3fca7bc7e97caac864ce27e509ebca9e9457b4acfa8f978787eea087704a89f823a35a916c216cabc04f9039828153f6fbb19d9970bbe1c867176ed5660232d9dc8a8f43e2570ea76c23c2fc1ceb9e58298267580b52353947642e462cfc0d1eb11f30bc6493207c7643848259f0b1195be2da655d967c2a237438d2ea04ced8e754454882945c1835a6c368b1c06549bdb21703b6f99c3db74cb796e1384f2be0cc0532d2697572fae94dbddd3712935fc185a534e47819053d7da678810c7a7a7ad393fc82dfb08f87225a6b97f8bcdc03d33f642e8a475b52b7344930caea618a4f8f07b766ed94c859263c1eef2d179523ab64e376bcd4228b4114aa66b699d877e37140e7787a8b169dfc757e070bc2b9e9ca3a3595bf4669bebbecda6aee446a9f00b6556267af63a77e92b65615abbc527a6411b189104475fe7412da044893e9b032552e68549165f01782946ea453242081f7f590696eb90cb25da37c5831317b298069573cdbbe3ff57193917e7d93311864cce00174d05669662ab56f73b6e8ee389f2cfe022060b4f9926c43c4590a0e35c9d3719e90b5ce77481fa0aeb4984e40a395b80ec1b32c505aecad1012cef98bd5314bf734d3ef6c97294275d884b19fa607644509206f2a5cbd7de884bad5396a4d00f94e82b9d3d85519a324503aebd0b8ee9b240ab1fce21ef25aa0bc9d67e9b0881ef35edbb2cff92cca203003f3905d9399769278a7bb0274d1515b19c28dafa84411e31c23a11d639b5c90b60e7e34dfb5a45d24555d2087961bb00e488464558da925ead1360f326e173e2362b76adbed82315a46d826aaae9249d5655bd6ae539e6ae59b3e5b4cae4b1e931c442458f2fa86d24198fe406c59d906dbb9c329a1fad44aab3b273b1083dd8add386ede59b177a360684e15f9a20663bda06061d0c89fbd44c95452db5074471c43456cf71c6bb26e2233f05a0126d2c9501d26843bce20b3c5057b4542ba7424355cf143757d67a3f20d3f886b0babf8561c9c14c3ee553acff93cdec8806fdb04d09a80443e6e5fb2a39d1f4c3ffda80933f3fa58e9673c18a6d83a058d870093746744ba43a7a4354b0e87c2c293835f75b40de82219ac1edf1b9b499b7c7a45ffcc569fc45358780707da80902469c0353c5d98a8ba046774757c7f83edee182d30485f8b99d9f74d54595e61df344652add8e11a4071cfe4000000000000000000000000000000050e171d2328'
const rotationDigest = 'f1aa3c3ebbc74772dda40185ac03ea2f0abd7d538ee0ae719615cc53c9ecbdae'
const rotatedAt = '1970-01-16T11:00:00+00:00'
const envelope = Object.freeze({
  rotation_id: rotation,
  tenant_id: org,
  asset_id: asset,
  enrollment_id: enrollment,
  invitation_id: invitation,
  old_key_fingerprint: oldKeyFingerprint,
  new_key_fingerprint: newKeyFingerprint,
  token_digest: tokenDigest,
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

function rotationBody(changes: Record<string, unknown> = {}) {
  return {
    envelope,
    token,
    old_public_key_hex: oldPublicKeyHex,
    old_signature_hex: oldSignatureHex,
    new_public_key_hex: newPublicKeyHex,
    new_signature_hex: newSignatureHex,
    ...changes,
  }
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
    if (url.endsWith('/rpc/sentinel_managed_rotate_enrollment_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.outcome === undefined
              ? { rotation, new_key_fingerprint: newKeyFingerprint, rotated_at: rotatedAt }
              : options.outcome,
          ),
          { status: options.outcomeStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedEnrollmentRotationDeps = {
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
  const res = await handleManagedEnrollmentRotation(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('canonical enrollment rotation proof', () => {
  it('verifies the fixed cross-runtime vector and exact digest', async () => {
    const verified = await verifyEnrollmentRotationSignatures(
      envelope,
      token,
      oldPublicKeyHex,
      oldSignatureHex,
      newPublicKeyHex,
      newSignatureHex,
    )
    expect(verified?.rotationDigest).toBe(rotationDigest)
    expect(verified?.oldPublicKeyHex).toBe(oldPublicKeyHex)
    expect(verified?.newPublicKeyHex).toBe(newPublicKeyHex)
    expect(enrollmentRotationIsFresh(envelope, 1100)).toBe(true)
    expect(enrollmentRotationIsFresh(envelope, 999)).toBe(false)
    expect(enrollmentRotationIsFresh(envelope, 1300)).toBe(false)
    expect(new TextDecoder().decode(canonicalEnrollmentRotation(envelope)!)).toBe(
      'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V2\n' +
        `${rotation}\n${org}\n${asset}\n${enrollment}\n${invitation}\n` +
        `${oldKeyFingerprint}\n${newKeyFingerprint}\n${tokenDigest}\n1000\n1300\n`,
    )
  })

  it('refuses tampering, wrong keys, token substitution and malformed shape', async () => {
    const wrongKey =
      'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c37584a6e4279aecee130eea890904536acf4553249923d4f0eba42de40472cce3349845612808d0e506b04e4fe1781b1c2aae0d61666c55401e81c7a97fa96806ffe1b720a40e33a11769b141aa0af327a7c2ba390d14185dd554bbd46f919d43c7586438fd284f7495ae584ee953852ea411facf2a6e1b95619f399dac5117149c8473d700e6905661b76d7918ec0a8db24e91ecd52ab2e75774d555ad3e28e2e946dcf0f45e6312b26d362776f5d55054978c3b241486535451b889ae3a6cb249a23cff2a99b9c1ee40430fb4628a5f2818bf94513c0e11061a2fbc9f4b0a76855b380a765812427657cef12cffb5e1c92e62b2f0ad2b42876e90669b4563ea609ff141cbe8ce9738353812fe2747a72e42eb6da23efa362bddbab852b087dfc2da6f4ee3207b1337ee15ce98942f0f14c176170548203b3786d68b49bed1ff1b7004fe86b35f2569190312d5a96e56a440b1cdf4749a8d72db60fcbb4533bfc08e9edd0414950eb2764c11d5055489aef5a2b9c432a6f71704d9c2d5a4adc8c77cf4bba50f002c7c169b865484c8ab2a96075b2a7e9935a4e4bc018aa7c07066488fd31e50372c1132f46440dc51f2e5f0561a28f5e4ca9a8b5b25c405fd626a7b86e6f4ce5e2b0baad4a83ebe197ea9e0a599dea31af1961adfff5c04ccdc5e917dd647baf5d3d0675d8cb84c74fd42c3a8e9af622b73af6135981220178aa49ed6f7ba7f15e2b469702fadb8cdbf82dc472e505d7ce9a108470815ec6a8ecf5148d7f12cf3ddbebde919fdeebf1836cb82038e5a167a58774ff2dfe4f8091d2b6b69f8620928df11312d45bd9125b8fef54d81c69c438d547b1304a390613b4c59063df93044455555e924843658f6943410359178cf66b886629be697a5fdfad5dd43a0e5f2249590f6063a431c3ef4f5c06f1726e144b041a882165515a82401eeb1cece050c5c211cdd6997d27e452681aab514b5635c3000d7ff2f8ab83f472fa2476be4461f51bef28c48a12dce04e28018885af938cce33e9af7fa77b99708ee7198fe4e0ef0d294828dc51f74a62469d1880967367b56cf470314dea7966ab9fe7fb36424d5642214e85d3e1f18250be8016c91b55fd6e6dc5cb55f67725ea5205945c8f1f833e4de81858a2afbb577aad41ebf74a4586dacd9bf3f85c9117d91a438cf0ff0ea7f94d0aeb960aa89959a661eee6883c3bff9eebc6df57ce0d5c8dd10c568c4149568768b3782bd05612146f850e2dbe7e67e5d1f1df19f2e61f3524422a587ae1f0515e8c54cf388c9bd005ac870600b547e6c58d2b8188da9424fc265883df0ff6a1440067b5e9dd7e7de3aff619a17091b40496661c70d2182a2e18bd665da0098594a91874c1fee87813db053faa183283aa1cdf32b0bd6c89b031810bc7a6e58ac9bcd607d24583e9ff9938a85b866d30bee6714e68001f5332775443094366b52db5d52791aaaff45697a8ced12c942eaa35d93e5685ad4567c5fb04ab85254d5f08fc3d484870bf8fe8682dcb1162417a892b9f564885aa9e207b8f3d44e48d4be8316bb9436ff0cb1dcfc3ddcee914dd03352d963013bab8235536ab6a72b786e6ca10f41830ae1893607e3b0fac7edcd95c4ca3002429821773f7d1a1468d98eb477d90c8c67cb9826d18d7b1a1a3d77878eacfe983a97ebf0aab885072e1b4c937f384baef44889cb4009fb527eed4b7d1a74c2fe362f97e64f5b8126db8cd3dcff538b3e58b67068858f954f457c8cb48831c2154378f964de777b6dbb4154d524922818ed3308ff607fa9f0300b4735c9014714d00758323af4b1e258a1fd9a52ee5117836bfca2162b0fe3665e252c55a4fddbccc8c0059758a30d6d22d0774fc57d898d321bf7874ff5b949ee3e7e6b1b6704a135baa299602d633ae8dcee4288fe0d48b14d4f0bc2e4579a56bf69ed7d2186d2da52730ef752743c52cd2e801d4c1e029994e23a98250911fc8b3d4a0cc6a9b4522767719c73c69a6189c8865a7a37c00540bc74ca1c5bc6c978fda8eca285858b844f2596cb19d83ea77f064734f6739edeb042516617759544729cc9255115bb70ffee2976824ddeeff8b5397fc91f1d75ad1d5e5d39b2b89e9d6fbce2ce3566960cdaf99107f58a6675fa5fb8ff45c14ec5dd75d4589e430551cc37ad75c034233093f4b08c9d62b271fcc9b1c4b48cac5b83d34d5e40a37a94ed5c79ab0dedf6c7d2cba5126b4d4f1025048160f9dc39919f827906413e9b0f2eb1f7aabe2b38f8cb63e51660bdf1b374a6b77a4a1d6f12801dc37fbcd50d5286cb6ebcbb7322c819757917245475aa930a97e5089f78f5cedef586c866c886fa7feebb53449a78e4789a4c17d938b8a980d3bb8c1021e96a8f28c39ffd73961bc8167b5fc65f746d72b8037ebb48f050cb017c5926a7eca3c73935ab7961b5e3998b2e0e218da9b8db376fabf666f7683b9bfd250fcaa7f3dce3587aa10ffaa641ea7037834256ac897702fb65d589d66e8b9ef53b9f377791a409b23f6dfa925eddb1b9de2b1cca56f9f39f0c308700731dd9d651533d2c07dee1c09637ad646cfa04815b25052156af2a130c9e822b12d93f001369aee447f81cb120b2df5a3af64fbd5b8b942d5758fe4486fddb2ea81ed9b7141bbf9a546c87ce494c537bc330e05e364e2663d9d64bf92da3016a26f6840852376e199759cc3d6cc90369200a18805fb6bfb43336fe64d370c8837b0cb4d53ec03c6cf376257d4c4'
    const cases: Array<[unknown, string, string, string, string, string]> = [
      [
        { ...envelope, tenant_id: '00000000-0000-0000-0000-000000000009' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, token_digest: '0'.repeat(64) },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, extra: true },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, tenant_id: 'A0000000-0000-0000-0000-000000000001' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, issued_at: '1000', expires_at: '1301' },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        { ...envelope, new_key_fingerprint: oldKeyFingerprint },
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [
        envelope,
        'b'.repeat(64),
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [envelope, token, wrongKey, oldSignatureHex, newPublicKeyHex, newSignatureHex],
      [
        envelope,
        token,
        oldPublicKeyHex,
        `0${oldSignatureHex.slice(1)}`,
        newPublicKeyHex,
        newSignatureHex,
      ],
      [envelope, token, oldPublicKeyHex, oldSignatureHex, wrongKey, newSignatureHex],
      [
        envelope,
        token,
        oldPublicKeyHex,
        oldSignatureHex,
        newPublicKeyHex,
        `1${newSignatureHex.slice(1)}`,
      ],
    ]
    for (const [value, secret, oldKey, oldSignature, newKey, newSignature] of cases) {
      expect(
        await verifyEnrollmentRotationSignatures(
          value,
          secret,
          oldKey,
          oldSignature,
          newKey,
          newSignature,
        ),
      ).toBeNull()
    }
  })
})

describe('managed enrollment rotation endpoint', () => {
  it('verifies and rotates through the enrollment verifier with exact proof facts', async () => {
    const { res, calls } = await handle(rotationBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({
      status: 'rotated',
      rotation_id: rotation,
      new_key_fingerprint: newKeyFingerprint,
      rotated_at: rotatedAt,
    })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_rotate_enrollment_key',
    ])
    expect(calls[0].args).toEqual({
      p_org: org,
      p_asset: asset,
      p_enrollment: enrollment,
      p_invitation: invitation,
      p_rotation: rotation,
      p_old_key_fingerprint: oldKeyFingerprint,
      p_new_key_fingerprint: newKeyFingerprint,
      p_old_public_key_hex: oldPublicKeyHex,
      p_new_public_key_hex: newPublicKeyHex,
      p_rotation_digest: rotationDigest,
      p_token_digest: tokenDigest,
      p_old_signature_hex: oldSignatureHex,
      p_new_signature_hex: newSignatureHex,
      p_issued_at: '1970-01-01T00:16:40.000Z',
      p_proof_expires_at: '1970-01-01T00:21:40.000Z',
    })
  })

  it('refuses malformed transport shape and bad proof before database access', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...rotationBody(), extra: true }),
      JSON.stringify(rotationBody({ token: '00' })),
      JSON.stringify(rotationBody({ old_public_key_hex: '00' })),
      JSON.stringify(rotationBody({ new_signature_hex: 'zz' })),
      JSON.stringify(rotationBody({ envelope: { ...envelope, extra: true } })),
      JSON.stringify(
        rotationBody({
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
    const res = await handleManagedEnrollmentRotation(
      request(rotationBody()),
      f.deps,
      minuteLimiter(10),
    )
    expect(res.status).toBe(200)
    expect(f.calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_rotate_enrollment_key',
    ])
  })

  it('does not rotate on SQL refusal and fails closed on database failure or malformed success', async () => {
    const refused = await handle(rotationBody(), { outcome: null })
    expect(refused.res.status).toBe(422)
    for (
      const options of [
        { outcomeStatus: 500 },
        { outcome: true },
        { outcome: { rotation } },
        { outcome: { rotation, new_key_fingerprint: newKeyFingerprint, rotated_at: 42 } },
        {
          outcome: {
            rotation: enrollment,
            new_key_fingerprint: newKeyFingerprint,
            rotated_at: rotatedAt,
          },
        },
        { outcome: { rotation, new_key_fingerprint: oldKeyFingerprint, rotated_at: rotatedAt } },
      ]
    ) {
      const { res } = await handle(rotationBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed enrollment ceiling before rotation verification', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedEnrollmentRotationDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedEnrollmentRotationHandler(deps)(request(rotationBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_enrollment_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed enrollment ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedEnrollmentRotationDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedEnrollmentRotationHandler(deps)(request(rotationBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local rotation-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedEnrollmentRotation(request(rotationBody()), f.deps, allow)
    const second = await handleManagedEnrollmentRotation(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
