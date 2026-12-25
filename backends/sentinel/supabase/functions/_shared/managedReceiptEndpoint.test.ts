import { describe, it } from '@std/testing/bdd'
import { expect } from '@std/expect'
import {
  createManagedReceiptHandler,
  handleManagedReceipt,
  type ManagedReceiptDeps,
} from './managedReceiptEndpoint.ts'
import { minuteLimiter } from './managedVerifierTransport.ts'

const org = '00000000-0000-0000-0000-000000000001'
const command = '00000000-0000-0000-0000-000000000101'
const receipt = '00000000-0000-0000-0000-000000000201'
const envelope = Object.freeze({
  receipt_id: receipt,
  tenant_id: org,
  command_id: command,
  asset_id: '00000000-0000-0000-0000-000000000002',
  enrollment_id: '00000000-0000-0000-0000-000000000003',
  nonce: 'b'.repeat(64),
  outcome: 'succeeded',
  receipted_at: '1100',
})
const publicKey =
  'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c37584a6e4279aecee130eea890904536acf4553249923d4f0eba42de40472cce3349845612808d0e506b04e4fe1781b1c2aae0d61666c55401e81c7a97fa96806ffe1b720a40e33a11769b141aa0af327a7c2ba390d14185dd554bbd46f919d43c7586438fd284f7495ae584ee953852ea411facf2a6e1b95619f399dac5117149c8473d700e6905661b76d7918ec0a8db24e91ecd52ab2e75774d555ad3e28e2e946dcf0f45e6312b26d362776f5d55054978c3b241486535451b889ae3a6cb249a23cff2a99b9c1ee40430fb4628a5f2818bf94513c0e11061a2fbc9f4b0a76855b380a765812427657cef12cffb5e1c92e62b2f0ad2b42876e90669b4563ea609ff141cbe8ce9738353812fe2747a72e42eb6da23efa362bddbab852b087dfc2da6f4ee3207b1337ee15ce98942f0f14c176170548203b3786d68b49bed1ff1b7004fe86b35f2569190312d5a96e56a440b1cdf4749a8d72db60fcbb4533bfc08e9edd0414950eb2764c11d5055489aef5a2b9c432a6f71704d9c2d5a4adc8c77cf4bba50f002c7c169b865484c8ab2a96075b2a7e9935a4e4bc018aa7c07066488fd31e50372c1132f46440dc51f2e5f0561a28f5e4ca9a8b5b25c405fd626a7b86e6f4ce5e2b0baad4a83ebe197ea9e0a599dea31af1961adfff5c04ccdc5e917dd647baf5d3d0675d8cb84c74fd42c3a8e9af622b73af6135981220178aa49ed6f7ba7f15e2b469702fadb8cdbf82dc472e505d7ce9a108470815ec6a8ecf5148d7f12cf3ddbebde919fdeebf1836cb82038e5a167a58774ff2dfe4f8091d2b6b69f8620928df11312d45bd9125b8fef54d81c69c438d547b1304a390613b4c59063df93044455555e924843658f6943410359178cf66b886629be697a5fdfad5dd43a0e5f2249590f6063a431c3ef4f5c06f1726e144b041a882165515a82401eeb1cece050c5c211cdd6997d27e452681aab514b5635c3000d7ff2f8ab83f472fa2476be4461f51bef28c48a12dce04e28018885af938cce33e9af7fa77b99708ee7198fe4e0ef0d294828dc51f74a62469d1880967367b56cf470314dea7966ab9fe7fb36424d5642214e85d3e1f18250be8016c91b55fd6e6dc5cb55f67725ea5205945c8f1f833e4de81858a2afbb577aad41ebf74a4586dacd9bf3f85c9117d91a438cf0ff0ea7f94d0aeb960aa89959a661eee6883c3bff9eebc6df57ce0d5c8dd10c568c4149568768b3782bd05612146f850e2dbe7e67e5d1f1df19f2e61f3524422a587ae1f0515e8c54cf388c9bd005ac870600b547e6c58d2b8188da9424fc265883df0ff6a1440067b5e9dd7e7de3aff619a17091b40496661c70d2182a2e18bd665da0098594a91874c1fee87813db053faa183283aa1cdf32b0bd6c89b031810bc7a6e58ac9bcd607d24583e9ff9938a85b866d30bee6714e68001f5332775443094366b52db5d52791aaaff45697a8ced12c942eaa35d93e5685ad4567c5fb04ab85254d5f08fc3d484870bf8fe8682dcb1162417a892b9f564885aa9e207b8f3d44e48d4be8316bb9436ff0cb1dcfc3ddcee914dd03352d963013bab8235536ab6a72b786e6ca10f41830ae1893607e3b0fac7edcd95c4ca3002429821773f7d1a1468d98eb477d90c8c67cb9826d18d7b1a1a3d77878eacfe983a97ebf0aab885072e1b4c937f384baef44889cb4009fb527eed4b7d1a74c2fe362f97e64f5b8126db8cd3dcff538b3e58b67068858f954f457c8cb48831c2154378f964de777b6dbb4154d524922818ed3308ff607fa9f0300b4735c9014714d00758323af4b1e258a1fd9a52ee5117836bfca2162b0fe3665e252c55a4fddbccc8c0059758a30d6d22d0774fc57d898d321bf7874ff5b949ee3e7e6b1b6704a135baa299602d633ae8dcee4288fe0d48b14d4f0bc2e4579a56bf69ed7d2186d2da52730ef752743c52cd2e801d4c1e029994e23a98250911fc8b3d4a0cc6a9b4522767719c73c69a6189c8865a7a37c00540bc74ca1c5bc6c978fda8eca285858b844f2596cb19d83ea77f064734f6739edeb042516617759544729cc9255115bb70ffee2976824ddeeff8b5397fc91f1d75ad1d5e5d39b2b89e9d6fbce2ce3566960cdaf99107f58a6675fa5fb8ff45c14ec5dd75d4589e430551cc37ad75c034233093f4b08c9d62b271fcc9b1c4b48cac5b83d34d5e40a37a94ed5c79ab0dedf6c7d2cba5126b4d4f1025048160f9dc39919f827906413e9b0f2eb1f7aabe2b38f8cb63e51660bdf1b374a6b77a4a1d6f12801dc37fbcd50d5286cb6ebcbb7322c819757917245475aa930a97e5089f78f5cedef586c866c886fa7feebb53449a78e4789a4c17d938b8a980d3bb8c1021e96a8f28c39ffd73961bc8167b5fc65f746d72b8037ebb48f050cb017c5926a7eca3c73935ab7961b5e3998b2e0e218da9b8db376fabf666f7683b9bfd250fcaa7f3dce3587aa10ffaa641ea7037834256ac897702fb65d589d66e8b9ef53b9f377791a409b23f6dfa925eddb1b9de2b1cca56f9f39f0c308700731dd9d651533d2c07dee1c09637ad646cfa04815b25052156af2a130c9e822b12d93f001369aee447f81cb120b2df5a3af64fbd5b8b942d5758fe4486fddb2ea81ed9b7141bbf9a546c87ce494c537bc330e05e364e2663d9d64bf92da3016a26f6840852376e199759cc3d6cc90369200a18805fb6bfb43336fe64d370c8837b0cb4d53ec03c6cf376257d4c4'
const fingerprint = '7213a65149ebf0b48c7ded9d06e7469ea21a21fc166f5a222375e3d278c28d84'
const rotatedPublicKey =
  '91a28a0b74381593a4d9469579208926afc8ad82c8839b7644359b9eba9a4b3a633be85acb5325067a43d23d77ad196e7b8e69473b72b8374a6443b1380afab1d3bbc0170e94244379625c1d4715f727792c7ef96c45a321947cb3b9838ac722c93eea05c225e09cb80c9b8c4ad1c25064be17175c00934eb467d6ee7f2ae6749106efa2732fa009582116277f949e99e647f58325b722bedf2e397d076fad6decb149720879b29e52bd9c9313ffe544ae5c037063dac226fbec37e5cda0fd8df16a1faf34f473e9dd4045f9fe8a0233c64d450d2d894bb8c3617f86dcaea368a94997c4dce97818e624b309d31ec3b74546347fef2b608d1544b2034eb8c72dd6fd44c4d7acb4d838e7e24396f3b156640b4ad439ce690f4883bac940b8dc2cae9081c8a6dd2078e8fc8699c1cfd2a1b8020e7c4fae4e046d083719a9506d3723937c78bed18758bd8a2352f4ee8d0a4df7f9950d8760db2e36921c8107578a54dfb8cf2a03ac6be74d50853c73abdc1714f5c514c7d6495176853a0cbf09220d1e28bf70047e829f1cf4b64097a5e36ea1132d7d502f6576b34251ff68eb80556322c7fe2fae9f1c73898eb9ebb3096e387a5e2bb22ef6b7ad186c3393b2cef46bf60d84794d2c8980a4d9a3846633fac556117fcd55a556b0940cd68b1edde8ddb2c9a85fe2042a27648bd667ee47daf1fa0d4c1dd19a2c121ac04c51d864a35059ec5f26a5cdcc37c940efa14d4ba8b592329fefea6bc13343eb840d3d49381dbc71c733ce36637a531b619a224bbda0d5387ec0cb7573e616b57f0c5c079591b053a2aa85570e3a452cef2c4a84ff606b10bbf53f4cf8748dde6a5a19b170645a1e1ae9b6ec68a8d528f9d96609d7a433e2ba5f0ceb9391617e3b420bb6ab8c66afb1b105a11246d938a57a07720d2161ca88c8b27391e8df8dcc6c5d850c2468d27d0738a7d6bc7e17303758feaaa8096423a56d548cd6c87c2d5bb0e916ee754a5e7492efc78af02826f3682e89e0ad44b5b52a0f6f4288f4c44e64792338bea905ccb20dd11b009f5063a7ef71f4f99d3cdcca52ff12ca6c03cc9fc80d443dbe42b86b2453bf0b1bc1e60d97c6d130a00aed55011b8df44dcc2f7397aed7b10e36a1e71a553c4cfc7bdc173bc31693ec90ccfb30f4cfc1ce0d109e04d25eddad4ebcf312bd6263d1ee1599f1dbceb26de61dfccd090d752660ab2791407a7887067297c533fd7e0bf438613d9e2f17a4feb94ef0aba519fc3abe0202a7814185704c19d6e67da82c35cea1f046a700635c7fb68802c5c21ff43e7ea7efecb9a43add926783c825c169d9cfa3a4243d6fee46888203bc6b6d82dfaffe6fc264da609c5ec2108302a87531e1978827a16ac4a23771a3329ee38fd4d76af47e87085b99c0c63819db2624b95f0e5ee0cfea7bc16db6d24c2d369f533ae00a64586982ad7fb97ae4ef4a71b6fcc3fa0550008b02526c1d1924fffd448d3164226d4f740d2f01bbb8a1ab3dca9451c36a0fa9680b774ef407dbe0ea812bf2011d3877dcc4c060d2919cf3472e839bb61a395b772ed36a48b4499a2a5e42688e4b083057572daee9c1774a1bd76e1217e641d15376ab486a873c9314ff24a78a7c53e9f28e95d9997e91990cb8253bec0cfd28941ee0db3a08e5530462c964e18b082008ecb8579b0fb9ad1f0c6fef8ff817a1bf8f35192922d26e4a32fe4a24e3dc228b87b28446d44dd41212aadf9b4de7baa19cf434d445429bf9bc789a28282ccebd78ba72b37a736228b0879c0a655c4bcae6d00e8168367469a42fe7ded22ace7e05be8fbdbd1c99b517dc9b890129d30d5215c81b0eb91be208c83e269457dc2193527c233bd3e13aa60224f77326ff13f5a800e2147e0d4d6d3e071361394c356170c53d37683acd52e77ddbce1f73606371e4f93889dd1f4a0e2f1952e03e08afeea921906575ffa40395d268cbbc12d251c9a277f3bb27fb4d4145e16d831be256d8e35c8ad4a8ebf4691a60c5e1679a83cd3f90530e97f742be05abf56c88e7356fb83db64ff3c4ddd4c6ce6b8bacd350e1dbb4faf658a2a50b6b04422eedca368f23b0936d2326d5f4271fb618d2f756ff8384d4474704bccc89d96ea29884d6395c865b0d7309e2230667968ce2b135f329bdc93e67f5998d0efa80b9b3bf2e939ad001a05ca51cf433b15f6745316fc8230023a57f4f3de810d652f0e66590c2ff43ed3365e8ecd1a60c6c3d5fe339f647d0e8d88bcd8280f1e2cfa0d5e6c4b74af6cd6db88c6aa59e9a2ca6206ce22edfe81af4d09646bfd1ad68075355a50f5178e776070c251d4a6406968b777b1f2bce82172325e16efd1c9b081a8a8e04eb91cb949052ebded6e9afaae5030a87cd60a4c832b615240d4bbb2afe336f01380ce747ec3bd8b84857b1e4944989bbf7c2d3f791211282eada551dc2e76128316cd24a49f53e8c0f2a229cf8e9e2efd509568ed7e49c8104c741099293cb85ba0af2aead153b35a61fc6494fc9edc21e7c77c1c994b5d742db4ff9cb7690b53f004e8c8feb8a3832a27177b0db93fa6cf1b996f454ec8bc8a05bbcba135dca71b5d0048a28ff51b6b5132ae428d7b0d9ea1557809692a3b1ddd11b5088b74fd18d5918fc63ea7c134a96fc73fd61c2f189ff4b62581db6bd2f32debe84811699d67a0dfce96a470da3392a78950c0c0e4b0500edea4c05c24ae0d15a96f3e7b01aa4d58e25c193fb2edadb0d9376e586333f11942f94aa1ddf5f416f8cb02df86683808b8adb0997a83f5933f298aa25e53276df283ad1'
const rotatedFingerprint = 'f511ccdfe49bfa6be336a39cefad843780b6516e45ef12c123cf2b1e8f468392'
const signature =
  '5bb549a25904b6b4dcb7134bceac4b001816253852fcba6167d181c576d42d08266211f6bc88ba84fd4a5643b5820a61cd24fb2689950c9647443354271e1007e98a12b50b5a7514cfcc10c09c91ec468d8b11d3cfa6ef71fc065fc5f995a72a0dce03f538180a6cb944e216ab0ff4e786e1b229bddf934cb81c3eaf238ff9df7b8f14312a75fb29f50bf5feffcb032fc8556205342923ab7c9f46af158923b6b4a0a36d8d1c11ea825b0bd5188509db3454cae3c1b0bc53be536beb7a2855c98f75db026472c6a25888dfca23d58dd0f69bbe78b31daa570b5e642ac01e8438cbd6c8fce0e124f8f9864afe1ae4407a28623a29fb66a01cbf151333f1000a89c6c23bf538dbcf16fd5b6aea5d25e869b54a02e7ed0446f9b5461b82f051cf3983ef35fdf758bd92cc876c888bee5f83f7912157ecbf53d0b5088a194855a84b9254dcc4f47e2c75ab08bf10b8f1bac3c764956d8318efb26743d8709209f409188eef911c36992cbf6bca04726b919a7fdafd5a7db74c3498e18919118212ab91b63964189cba02616f0421007bd7b6981ff8f185bda127e6b80d1336c534d183b13e73114ddcff432a3751d5715b5cbda297dc8a4a8f71805ca5b8c4d5a5724dd927261d1dd69098bc098509a0685564479646dbcc5cc9c4a54afff9b993935568c4d8e964607fb645673ee7274d69813fca5ca8e606e3e829ae07a2a07a9f7aff929fbb79e7dc58ea05cf9f94814973ffef8cd262c8248e54f12e87111d32272c73130319b49edbcf2974a5afff3840f5612db0cb2aeefc50f7949e673cd24df31cb5b166d2f62a74ae87b0a6cdad46372cd3f64a9c6a3d30196db63631db98fcbe66a8c3afe678abbcf2e749b01694c169a8b060299b53b9a95ece873da83952ccedac476ef115fc1dbea324df5b632f22afda16f5537ffb52bfde1243ddd7dfe89b79a5339ba80db7961845e4a446a2d209397509c68b3ca556dd8b3eea014bec5fd7bf845d4165284a439a0608e4e3bfe75422b75550b207d7ab8ae7df11457d609c5779beb3e4909bcb508724ff6ba1bf3d59c734bf24b69530216133f842bc9f954d0915d97d5f189bb73b1d14383af47065b5873a4b9757c3f34a537f7d651082c9bf9410a006c9c2e5faeec0cc052efd1fd1ff9bc3128f41259d3d7389f103a9c5aeac6ddb5e8244b5afa1b9dfa2678887579e8c1b3055c553d23f85b67a98a20e4d75d2d60bae4a1c5c5c04c953113f25e2d3f5266e9450a28d89f2f910e0015f4c190f9f6ed547c62264b6e80fc73c63ba3d115d9781f9f1347c77d226dfcdf4c7d430b1c316154c42dc0fa5795f32bb6bf490021973574d673f4b4e4f0b5e07d56bad28815dbfee63fb45da82fdaeba0be9d6c74fc1be546041177085bcb8ef4dfa919b1c9fcb900cb66fe47dc72c9cd77dab1172d635cf825d0d74b05407f26276b260346cfc1223a52c1a409580c19e83e9ecf3dfab4e0a84cc6558645b79491a6300fd03d1b7d22e9f91297e40ff3f414fd7a50ceacd40d5ccea0b7f9fc99f201b24f98d0a1275ed0168704ead17a691eeb3bcf3bf9d542e2a15568400318a0b5da712ee17ab8b0ac2bb8f3156500bd555a62722c422b74255b8f7a4e104f33a753da5df443fad2b4f7ab7024fb48f268e5271a05b1fde71e4ae9fad30ef2e354eed224e1510c1c89d1536511c3bbfe4e5f1b6e95a36fd436ab5bfc6eb0aeeba93da38abf77b4eb6ef337e57fdd5a744c80aa34136ead015adfd8cac8938c4566a95a98a3b58ac9ee2a6d024a45a65b85cc69b87c4deecf4da2c6af4005452fa920950a92018199ad0e9bccefe7b794d40c1e28cd2eed8a6b1e652a4107ac7002c3794953fd14a7090b6a8229e13293498d0c5a1ff5e4b0836ae228110de4dcffc4a33c0294c07d58ce42c289796be38bbb85b18f56f369d4e1823a0b1d8ce00476cd6fa3de77ee6e68a9d3f6e229b949e44837d69bb25eaa279b074f8eda8dc1f173205e132d0c60a9c561f935f7cbcb39dc63687956d43c2cdaff3ab5c7addfea17cd1bb39ce343227b68b77c16a87885435c917fc74b8f69dcfb5dbd812ea80e2da76c0c964db38c17ef28866a93f4dbc2cce80b95d706ccfbee4130fe6fedd01c1f6b833162c661e533111d1d63cb1ef71bfdeee18ec94583ad73544be2cfeb2b2aa50fcacbd822f20c27b84d9798882b970aa031810200d27b65d18549d5fa5038d07cb2dd07b427c96d98e624df01cd28b17b32be9a5a30ca777aeb5fc726ea49a5c429f9968656d5e3921d3b6aeecc8e82be5536d9a251b36f985fc61efd103eefc753d2c3afb6dc77e9ab8f97c65f43d04782489ad6b6fc0ebfe36804d6f384d658ab4bb1a830fd1a38e4b6a8cda40a0eb9eed0f2cf1e7ad0642b7ad307a81100edb4c45138aa0a053b541281fafc6172e4beab3db35d1c43906b04e50f8bb093c3075d12682f564ae3b8d556ad51e35ef024680baa6288e9e4e5efac974b9beff1c8ca912cf9a37c81c469323471af258371e6547fde85cc2eec7a4d0d39d21a038344425e85c7c45b1ca17312c8da7346b2c3cb881bcca4dddbcd6d79f2bc0376e231110debc85b19bf9e88e09bfd9a8145ed3954bc2637d425c3a019fafff3ffcb169bc5f4bc8456d60ac8b7806be735883be239132f106b8f21a75241a93b3d66200b5cc0ad09b904e264f2d80dc63086b0f55194c699fe07ff8947c8a1f5fdecbc395b41be955dc9f00291f0e80f15710fa5178ebacde8d6d4659a43f4bec346fb77fd54b5acf0ea43660d51d3ab1c490c25b15c6b45d8370fbaef2c2d3f61fc374eeaa3b071f173ace068cc5ff006e91917c70e717756b92db29700d85d6ce7551ce341904ddfe9b720b65cce5d18b56b1764efdb8a40f0986011287c23e978dcd660f868a556664d7850753388ccb070d6bb2b2745c4e61b030f77748983c8b998ae8971423a18d23298b99be2d1f746fb9da1ec9ae976385dd5f4c540f8df5fa7ac12243b419c6638788b0d167ff1b514e8751d9ba780fac1b0d5a135b2e25dc31a1eaaa24fff9ae2cd7eb3abe63e4342c802e7ceee198c2050591fb4fbd70a7efb088ee0a57c51929f57e5f4140ea8666f1c670fc96d92829ad19d8d3e611f15758a5640de072b20e5adff291a5d6ab2a06843a229b2afb6c13c10a85928e669748ed718a2a26518013c9783b712423402b9fd137bb7ff00891a6a3afd9f2c880cc1adf93e289e9993520c2bc8ca917983e48da698b310e7ab63c00896fc7ee3c55f736e27d82ae8a219a711121bc833128be1e8e199443673ae9cc8ba2604f2dc6c42f9c2bd9a9ad40f4b39fae40e5fbba1fb88be160ded964ddcc5fa50444a0e525ec5d4a994344af6cffa3a2ce6ecead36c877e779a3e8c47a27f2ad203ba971a06f8528510c6ed16071be94353ccb3f07b13bcbafb66630eb3597a425b37106a7ffa539a190e444757b2e92be43696752f4fae954b07939c68581910100ad8f009281ebe8d73cdb5f5614d323ac4b3f76c720c20b262be448c50f259e144520cfe43646755a9ed5aeb9b31a92b86d05704b1aade2391b17e02322bb772df9c02ea4433cdfd68ec891983df4a3322c62ebb672e73fdb3e361925849aab520a4068ebb6959fdfaf043cbed0cc98a424ad8fd1bc303f803003fe9491fff485378059cc98f48464ac4636ba117d98ad08a6bdbba14584f98b02d5a53346c378efe8772968de0f244092da32d2ef1536eb7f2b570493188d7ac11199a60e457d616f0350a6edd5c24caac6e8d748695244aa7a776a6b10e9c3dd1fb433481f7acc03aba68113db5ecbbbd42b6e9025aaf2eabc16cb8ace09accb3e453edd926a158b570d2e3849bb26543ac6c2e56d1b7f71bd25ea6580cfef4a87427f5130f598452acfa0314399adcca6f7609c4f00fc5bf1936299c76daf434e96f60ee0f85cffbc7cdfb745d77181c9387d0afb9263dd09b339975c410e8e1929e9591d330ddff145268b4065e44ea4d72e0978815cb0454ad7dba36b7e76e4aabe0bc544a00ec93e6704cf83db1e7d842b5e18269a75e3ab9d6bcf9185a692a5fbc62cf848278aaca2178554dcabe956c72ce1cf28f978b3f7e9f0e14f9b98da8a77114d8380e46e4ec6fbbd126c127b044583fc916125bb57ced7a312844fb69ab133796af87ec203d8e2ccaa74041fc725585fff6923485afa879abf621662192d515f9aa1fea12961cd9e008192bf1d16f3ac160b756ff6417f19f7ea33789b52a405949817a0bc04df6e04283bbffc4e318ce9d17ebae2eee8ae1b2804c48382f65215846763ce11b16458fe0cc4b5c1a2e3b049d85e22c3107da5ee802c7c538974f6bc0dead81fd87a2851691e858e748dd4070135d6abe60f0e0853818934cacf766ec72099acae84a9921e6e26c67d53508368cf288f73f03566454a88e658b2ef7066b8c49ba9fc46c21592de8d77ae330a304b470d4c252cdece74e2fc77c8d1baa083d1892de72990d5fd83829ce042b34891eda8ea9f69c4b8cf5aa75f39699a4189456ed31dc552e7c48fe609a2fa64b2339c8569005ad709eb5f7a6759a9a036552b3bc951f22bdc874747f4c6174d8fd8f010292610cf8092dcd02d25adac2de07b534849c420332bc1c96a9396c879e334b1c3249fe8e781bd7894fe0c0d1a2a982e3537393e7a8c9ba3ba445cace7eefafb7dbdc42f4a8aa7d90000000000000000000000000000000000000000000000000005090f16191e'
const digest = '2ccdaa3b4554dfbed40766af428dda4ff5471dfc1aacdace1a31d7206b9a99ac'

type Call = { url: string; args: Record<string, unknown>; authorization: string | null }

function request(body: unknown): Request {
  return new Request('https://edge.example/', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  })
}

function receiptBody(changes: Record<string, unknown> = {}) {
  return { envelope, signature_hex: signature, ...changes }
}

function fixture(options: {
  deviceRows?: unknown
  exactRows?: unknown
  recorded?: unknown
  deviceStatus?: number
  exactStatus?: number
  recordStatus?: number
  rateResult?: unknown
  rateStatus?: number
} = {}) {
  const calls: Call[] = []
  const fetchImpl = (input: string | URL | Request, init?: RequestInit): Promise<Response> => {
    const url = String(input)
    const args = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>
    calls.push({ url, args, authorization: new Headers(init?.headers).get('authorization') })
    if (url.endsWith('/rpc/sentinel_receipt_rate_limit')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.rateResult === undefined ? true : options.rateResult),
          { status: options.rateStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_receipt_device_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(
            options.deviceRows ?? [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
          ),
          { status: options.deviceStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_receipt_exact_key')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.exactRows ?? []),
          { status: options.exactStatus ?? 200 },
        ),
      )
    }
    if (url.endsWith('/rpc/sentinel_managed_record_receipt')) {
      return Promise.resolve(
        new Response(
          JSON.stringify(options.recorded === undefined ? receipt : options.recorded),
          { status: options.recordStatus ?? 200 },
        ),
      )
    }
    return Promise.resolve(new Response('null', { status: 404 }))
  }
  const deps: ManagedReceiptDeps = {
    env: (name) =>
      ({
        SUPABASE_URL: 'https://db.example',
        SENTINEL_RECEIPT_VERIFIER_JWT: 'receipt-verifier-jwt',
      })[name],
    fetch: fetchImpl,
    now: () => 1_100_000,
  }
  return { calls, deps }
}

async function handle(body: unknown, options: Parameters<typeof fixture>[0] = {}) {
  const f = fixture(options)
  const res = await handleManagedReceipt(request(body), f.deps, minuteLimiter(10))
  return { res, calls: f.calls }
}

describe('managed receipt verification endpoint', () => {
  it('verifies and records through the narrow verifier role with exact receipt facts', async () => {
    const { res, calls } = await handle(receiptBody())
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'recorded', receipt_id: receipt })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_record_receipt',
    ])
    expect(calls.map((call) => call.authorization)).toEqual([
      'Bearer receipt-verifier-jwt',
      'Bearer receipt-verifier-jwt',
    ])
    expect(calls[0].args).toEqual({ p_org: org, p_command: command })
    expect(calls[1].args).toEqual({
      p_org: org,
      p_command: command,
      p_receipt: receipt,
      p_nonce: envelope.nonce,
      p_receipt_digest: digest,
      p_outcome: 'succeeded',
      p_signature_hex: signature,
      p_device_key_fingerprint: fingerprint,
      p_receipted_at: '1970-01-01T00:18:20.000Z',
    })
  })

  it('refuses malformed schema, uppercase UUIDs, extras and bad signatures before lookup', async () => {
    const bodies = [
      '{',
      JSON.stringify({ ...receiptBody(), extra: true }),
      JSON.stringify(receiptBody({
        envelope: { ...envelope, command_id: 'A0000000-0000-0000-0000-000000000101' },
      })),
      JSON.stringify(receiptBody({ envelope: { ...envelope, extra: 'field' } })),
      JSON.stringify(receiptBody({ signature_hex: 'zz' })),
      JSON.stringify(receiptBody({ envelope: { ...envelope, outcome: 'verified' } })),
    ]
    for (const body of bodies) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(400)
      expect(calls).toEqual([])
    }
  })

  it('refuses a future receipt timestamp before lookup or Date conversion', async () => {
    const futureEnvelope = { ...envelope, receipted_at: '999999999999999' }
    const futureSignature =
      'bb30a710519d7f3fd2c4a92a83138021eeda3683f7ce3a23cc5430abc63cac14578ace4a5b78bdb77f2afecd39a25aecba11116627b596bf750927ab33dd760507ac39d184b7a0d4de90b3c5741bf12506d845e95cdc61b921b18e6929c63a076ebb024fde0fde94f7a0825348974e017a88c16cc03f8d7e75141b10c6dc160c1e3d1c48cd284427f3eafd6f6771aed729b8ba493e927b589b525572569d556ee6899b7c38c03d59222c498b455b28b583f82d687073bdfb3bea0447453c4b3f733ced606628d7462567c3389a477afadd110e0dcdd357aadfe5a16558bb4b5d3a6d6e003c5bdc4eec4af983b3f6e1b461c1f9e47ea9267a055e9dcae8ace138341a0d533b4bd1d957f284b01a9237fe9ecb35721d8ca73ff9bb8dcb7c1957ea36e2d5299a2998f5efc55889484dd4e4493dd1d3224225b860c39e7ded83e96f9e8c24b06baa160d474bb2d4fc3844c4841ec7deae60304070a0a467f1bf6e605f102be460ffa80f37cd3698b7ad9189882f06f70a66774f9343e2f8630a26586aee65e4c367f05b12ba93b4ff08b58bbd5e2cfb6c6db8ef6c6dea1355473054899ab9427cd499e38666267353038332a9e2a761c2d14f7c12dca3be0a5c914bea59ea57a0abfeb0335fa82fb3e8a16e09d8a11bec379cde640fde1b62b37a10dc2db34181505c114e5751e7f4baa3e30ff9284783a3f0eca52cbff1b6e159be77b0ce6da4be5156fd7734e92eb5cfc517e5f431a8c39a3b77c23ec5e0880f372a36d4db8562aaf006a5431f1af435e33656c1625e7988e5b6cba1cbf518bc140fcbadfd0b3be4f4327c67a6ef5d34bcf85a74533746efa428481893f2aec70a8fce398d6de80b58f45929cb6b88cb61434d33ffeb5f26d888fe12cd7a809914abd5b8bb8a74b3b643e25a36ae221d6b1e12bcb61664970bd06193b200e29bbce0de0e5f5ff4d9d07c15de55d1d00101d4deea085dbbb78856865bb3ec4fbbafc00d8dd1e0e8a9fa3d71ebf893efe4b721674997dc6dfcea5849d141d7a5f10be7f98b3e316c2125c04b0d50f9cb5b936953cdac4c5aad7f4dc85202d9f988e99d8b929a185830f624eab047efdbbe4d5ae4deaabe5b389b339dd8f90180db3f07ff5922d0f58046dc25e634816ebb34c25a409e38da831ac653cc1fb2f73fee8ab81e5663c0a99c06331ca45e56792250f3c7216539f007078ed64c88b641e7e0b3a55f8aa5cdd16de378eee867dadee84c64a061fb81fede39ace40b3184882f288a46b75d6bdbf57fd1f48660244fd4c61a967026ca20faf0b40282cd74728656539e412a504a3e9599c9e290ebbb72ce49f5f2439b1c5d6ce05c942df6c9b04746e4a537deb9a1002db0d0c3081a761f4df45cbb08aeb7f41899411473fa2fc943017b742c5661ae5e292dbfe361d2cf981a41b5b92b5c98ed50cb0f424e5f263f3a246eadc4271069347bae8e6b00dc8e5a882210561f8893299de1a413d759c54f1acaa6c75ebffdb5ea31a6ecad31fd44124dacfa971fe13ab42ffb2d1a3b0c5d9096e63a53e0206d9e10a1ec5c37e00865959e514c53cd662df27ff105b045baa883abbb9ffff0631908100f2fc78403705b18ad7ffc3eeeffc6c5824438edcdf1da1c6d712788d8743cf5a70ca94cdfeb67f392f3651ee8c0d10751787bd9f02646b9fe244216c0085ae2b70d3947f8538e78461002549ab2d20093c29b96d5896fdaf8dbfc5254370531ea09f47b9d6e744311446379b9a2d3b83e3498cc08799577e9de9e3f4d57f4385f5e01bb96d5ea025afb811e1fe8d51110d1302c34a0a6997dfd4cf98621d0733b202acd4476c68669c1f48e7377c95c7280accaaf308d3e83e8dd0cd6c98bf5776489e0f6ebc584e0aa1b6512199367fb842b88d7e8fdab324ac7fb9729b12b6c86437b417dfcc8c4b2da4f0a92b6e4d9b2ac16da8e896fdba0a7ed7544def4531a7883212acda5162443e8dd537dc526713109aec486ecc4fd1fe82a23c74463d20611166fcdaeae386de0f22e1e4153fb0af76276c94387e7359a5221456af5788b220185fe9ec89298d1e6fa824b914acd14465f52f3e5bf06c6d352aca72af9a0ff2302249a4e69c31b267db94f081f01282780f6a414bfd44c73a768a5c306d14622be2dce8e8b93156a9783067c79009afbbb26f525b4f2af28195bc71273354e9ca2cab7adc874e8dd7dc92f12fd0ecd1b07aaf8943772c55507fd029734888e321c864ba58b9a35ed4cb43e5e688629f96c00803e382f8b38d0c4946e1298746e8952b9c100ef65e2a09bf39755216c5a07fd4ab670317e3be05900061db9dede7766044413ba452a3cded9063f0487dab6da672a17bd2d4370d878b8ecea2c962b6af6b47e55b45bcc122c63260033442edb2997ff470dd21bdb89893c75fb8afcfc4f6e772e13b5b09533450f72ea51053aeac4b2c9971f2ffb8726a01074b7da5ca08588625fe5e5dd084baa12a2b61a9adf44570e0b09aeed80ea02459879206d594e827b3ca384b17fa991698fe7535a49c37a27ad66a5991107abecc9e7530d93eccf6f80171eefb359d30e754bd8a95a9c71a3419c096ee86ab272ad709093a49feeba12c3410e1b02d1decfe97dcfada33da1e84e4d405953fa1b95f27122ef52809b5162219932a946092ca73bf196e0fa5ad71b33151aa8dbcece4a8b04e3be71b13feeb4bed6962f56bb7926511a9e425281fb0365454e7277336d98fc3ecc86615ca1f563ead9e417b611f74214d918e945096f8c4a82c13ef11e74a1dfd4f6fda6fab1ef2c9e1bd68ac846d653cd481496197107cd1a3265c2d83c7841dfb3ba271b6762a397a2c14d25a29d3964593caadf3749372ec67f0ddbb6c5ae1f03c48f2d9cff9c2b382c2c34862bcc482ebe629ace1ee1701f2c1ebd3740793073e3978c8fde29430d973fef96db04e1bbb041a2cc2d1dcf3321d7cbcae88be8f86f057f35553cfe7dc8398dd0e6ab400b6da019835b4df8a052a4cd6e6ea8f86bcd32b3d24d4816fa602d334a3879b8ed7148216b908584c0fc36b0190183dcc99ce9016ea2438ed27ae2083589b7875929f287476db81d0c269997c66ee5c62fb70da391422c81c9b099195fceab4a2e35b98d2ad59a2f39be445a14a28d43adf01f9fd44c04e8714461b8b0564a2685cc1816303b92ec1724984e4874e5e3afac911ab6851383b704f5ebd45846729b65ec2efcd5b45662774b41d5909be398a7dce370c1336e230f0a92957300272034136d1625474d2af3fac14a94b7d189f034059684512de230e8bb3d2615cd250635f388bb564a01261ca4d952cc9e53bbd9e912b1de3bbb3ad69a4a0f32966d87b623feb929d812e8cbe2b99da2b56146b4c54cde1734610105b48c86b299db0417600c95aef3b42c89f570190d670b3709724fe34377fb46b4e4fb576f379710438963bbecc84bfb5c7d48081dbf37e83d9c2bbbea770fea862aad6ad5371b82acd868693dc7b557d50dee7361dc1fd68973553d32833efb774432c6eaa96b1350a17eb4ed684be5eae46428c86eabaa935ef136dafbfd9931bae9a324508af29cdc56c6163e84f0acb890d280286916b2b4238847bd72a786c0032d594cd199f9e8128434289b8077d7efe3ec5522a06d136600cbe177953b53a28f6157adedfecf5974cd7a5daa2e54031b65f01194d12e35559fb81adb3f234d6dab0222af6d9524d179dea8c106685bbc8dc45216566427a59e2a777b5339aa0b5193b8573f0be0d5c75680cf2006ce150f5d20201f324cf435ea4bdbfd7c8d8069a8608cb08da340bd26d126ba4a636ea1b86e791f2540d103013b080b9d1c3f739f4e43bb327361c3dd12e35bb08fd213e8b31da8b15bd75c00d39396951966fd4d78ea01b74b48990c3bc873f27b3e06911f5f22a6efb2917504f38e3a4c339358b7638d79437090e4dc5a0823d3cf2c109a1e15939a23f1e85eed6a9a4c44de257aada657862108592a213622bb984ee81ecb8d2539f503621b556cc9655b205de038b5d285baa8a334d494170af0b9c9faeb5d06d44c09df2fe470e8bdb8ad5b6e40ccea062918e12177cdfd5d0f73418c8851c147703033136e2f3af25915ca36585572492a1f923ff88e9967843027dd081b90a6a854c2e0ce87980e3109cd0aab670d82b693daa2707c4123c963603238abf0d051e8561babdc18e40fbc10e515555b5f54bfc52cf8d82720cc25d1fc955207849a0d2addb7bec05a8145d3918d5a9ab71b7c2f0839bdfd0a78b830aacb73ad02be97ee5736d38b752535fde1bb4013cb8c0de4d66811e39bad1623e6a8c409537164524a5bdd87073aa4b82e4ba5cb410ede54884a3cc2a7bac8a8ea4340253ed9986b0ba0c05f5a7c1044e86d2df04e0b2f398f5ddcc7881a60d3c1a5addf893f3b4509f6e3d0f22164dceea3e60fd4e188c985d5ba999ede423dda3d20713ed040a725453ca3e991c3f2909f972724a7e9ac2d6c463cdfffe10c03adec12be3e5c8611cf77c59c568c6c1891ba0ef931b994998158ba68809516a7aee8c608a2fbfd5c809c0139d9919418cc650552ce25e19249d392815144c5c692b0322d8a12a6532ecc725a1a66f2fee524cfac0f7d77f8e24b00644d49ec8a2e9ed0761df5f70c1c13464e7b395908313749e8553f9e2b1ed6fc025f626ea4cad1f803132859657dbbc7d95a6d7ea9b412152a6b6e7b7c9b9dea0000000000000000000000000000000000000001040c151a24'
    const { res, calls } = await handle(receiptBody({
      envelope: futureEnvelope,
      signature_hex: futureSignature,
    }))
    expect(res.status).toBe(422)
    expect(calls).toEqual([])
  })

  it('verifies every signed fact before recording', async () => {
    const alteredOutcome = receiptBody({ envelope: { ...envelope, outcome: 'failed' } })
    const alteredSignature = receiptBody({ signature_hex: `1${signature.slice(1)}` })
    for (const body of [alteredOutcome, alteredSignature]) {
      const { res, calls } = await handle(body)
      expect(res.status).toBe(422)
      expect(calls.map((call) => call.url)).toHaveLength(2)
    }
  })

  it('reconciles an exact retry signed by a rotated-out device key', async () => {
    const { res, calls } = await handle(receiptBody(), {
      deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
      exactRows: [{ public_key_hex: publicKey, key_fingerprint: fingerprint }],
    })
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'recorded', receipt_id: receipt })
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_receipt_exact_key',
      'sentinel_managed_record_receipt',
    ])
    expect(calls[1].args).toEqual({
      p_org: org,
      p_command: command,
      p_receipt: receipt,
      p_nonce: envelope.nonce,
      p_receipt_digest: digest,
      p_outcome: 'succeeded',
      p_signature_hex: signature,
      p_receipted_at: '1970-01-01T00:18:20.000Z',
    })
    expect(calls[2].args.p_device_key_fingerprint).toBe(fingerprint)
  })

  it('does not give a rotated-out key authority without exact immutable evidence', async () => {
    const { res, calls } = await handle(receiptBody(), {
      deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
      exactRows: [],
    })
    expect(res.status).toBe(422)
    expect(calls.map((call) => call.url.split('/rpc/')[1])).toEqual([
      'sentinel_managed_receipt_device_key',
      'sentinel_managed_receipt_exact_key',
    ])
  })

  it('fails closed on malformed exact-key evidence', async () => {
    for (
      const exactRows of [
        [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }],
        [{ public_key_hex: publicKey, key_fingerprint: fingerprint }, {
          public_key_hex: publicKey,
          key_fingerprint: fingerprint,
        }],
        {},
      ]
    ) {
      const { res } = await handle(receiptBody(), {
        deviceRows: [{ public_key_hex: rotatedPublicKey, key_fingerprint: rotatedFingerprint }],
        exactRows,
      })
      expect(res.status).toBe(503)
    }
  })

  it('does not record for an unknown device key or SQL refusal', async () => {
    for (const options of [{ deviceRows: [] }, { recorded: null }]) {
      const { res, calls } = await handle(receiptBody(), options)
      expect(res.status).toBe(422)
      expect(calls.length).toBe(options.deviceRows ? 1 : 2)
    }
  })

  it('fails closed on verifier/database unavailability or malformed success', async () => {
    for (
      const options of [
        { deviceStatus: 500 },
        { deviceRows: {} },
        { deviceRows: [{ public_key_hex: publicKey, key_fingerprint: '0'.repeat(64) }] },
        { recordStatus: 500 },
        { recorded: true },
        { recorded: '00000000-0000-0000-0000-000000000999' },
      ]
    ) {
      const { res } = await handle(receiptBody(), options)
      expect(res.status).toBe(503)
    }
  })

  it('wires the database-backed receipt ceiling before device-key lookup', async () => {
    const f = fixture()
    const env = f.deps.env
    const deps: ManagedReceiptDeps = {
      ...f.deps,
      env: (name) => name === 'SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
    }
    const res = await createManagedReceiptHandler(deps)(request(receiptBody()))
    expect(res.status).toBe(200)
    expect(f.calls[0].url.endsWith('/rpc/sentinel_receipt_rate_limit')).toBe(true)
    expect(f.calls[0].args).toEqual({ p_limit: 2 })
  })

  it('fails closed when the database-backed receipt ceiling refuses', async () => {
    for (const options of [{ rateResult: false }, { rateStatus: 500 }, { rateResult: null }]) {
      const f = fixture(options)
      const env = f.deps.env
      const deps: ManagedReceiptDeps = {
        ...f.deps,
        env: (name) => name === 'SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE' ? '2' : env(name),
      }
      const res = await createManagedReceiptHandler(deps)(request(receiptBody()))
      expect(res.status).toBe(429)
      expect(f.calls.map((call) => call.url)).toHaveLength(1)
    }
  })

  it('applies the instance-local device-request ceiling before reading another body', async () => {
    const f = fixture()
    const allow = minuteLimiter(1)
    const first = await handleManagedReceipt(request(receiptBody()), f.deps, allow)
    const second = await handleManagedReceipt(request('{'), f.deps, allow)
    expect(first.status).toBe(200)
    expect(second.status).toBe(429)
  })
})
