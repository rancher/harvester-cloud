#!/bin/bash

exec > >(sudo tee /var/log/harvester-install.log) 2>&1

set -euo pipefail

rm -f -- /tmp/harvester_download_done

# Set SELinux to permissive permanently
sudo setenforce 0 2>/dev/null || true
sudo sed -i 's/^SELINUX=.*/SELINUX=permissive/' /etc/selinux/config 2>/dev/null || true

# Libvirt service initialization and Harvester directory setup
sudo systemctl enable --now libvirtd
sudo mkdir -p /srv/www/harvester

# Configure Chrony for air-gapped setup (local NTP server)
if [ ${harvester_airgapped} == true ]; then
  sudo sed -i 's/^pool/#pool/' /etc/chrony.conf
  sudo sed -i 's/^server/#server/' /etc/chrony.conf
  sudo sed -i 's/^include/#include/' /etc/chrony.conf
  echo "local stratum 10" | sudo tee -a /etc/chrony.conf
  echo "allow 192.168.122.0/24" | sudo tee -a /etc/chrony.conf
  sudo systemctl restart chronyd
  sudo systemctl enable --now chronyd
fi

# Checksum definitions for configuration files (harvester-cloud templates)
NGINX_CONF_SUM="3faeb9f605b25ad4c2f6a2366dccfa3e917eb36e3fb5a78cbe3edbe937d20af20828dcc70b78983fe11d346fd0816fda7fb35b33cce9ae2821232d80d2a7f07d"
VLAN1_XML_SUM="50057fdcad0fefb9e9d38b0d560ea8fc94322f41f55bd44e98863692d8982df673fb0b9402fc0b999c929c57a867d71e233fc0e847e0b5b9dd8d0809778e7da3"
SOCAT_SERVICE_SUM="894325b20fda3e6ddd5685f436dbfbf2ddd086aa428925e25da03a72ca90161d8c087727002862cabe5ee7bd400f3e226455e3666456a8b592e392d2f00f373e"
RESTART_HARV_VM_SCRIPT_SUM="92b618d598898cd13d4665c7085e1fa96f85751f767793c3fb319679c6f66cebf4448abc48f49cff7acef2a605d72100118db2211f7338b2637be1e4fe94d718"

# Harvester artifacts version and checksum definitions
# 1.4.0
HARVESTER_v1_4_0_VMLINUZ_SUM_amd64="ec76548b47fe75a4f3cff8061b04eac1bf45f77823ff1b96822f5afa3e7a6901e56d3548d4b859c70f7da4b8036dc6fa4e7417545f633e5e3dbf09e26e923f3a"
HARVESTER_v1_4_0_INITRD_SUM_amd64="a009f21de7c9e7640d5b58a1339eb55a5aafc9d06f7554066608d36c15407077e6900825c7468952c0269bc4dd25bd3758b5afd2f287f92396b267ff23f9f411"
HARVESTER_v1_4_0_ROOTFS_SUM_amd64="12145d8ab3257bdc85db2ecee66da93d058769bc9c0be8af2d0586391eb8e69d112c8d9e0e4050433f4a31edf08ca1dd92ef55cfc10ffa9d0feae40c086536f4"
HARVESTER_v1_4_0_ISO_SUM_amd64="f076630dee44dcf7105ff3bf5f98d671d42d474228007f6133c12d3795c3c747a34eb8f3bb9f18f58e6083fcc1df3bcf2b25da1a117d59657c746fda4f2df085"
# 1.4.1
HARVESTER_v1_4_1_VMLINUZ_SUM_amd64="4ca4a8f8106f736a92e11ae56aa91ad1d1e511b510be6dbecf2b784683ac795b26c701aaa1498e8350f6601c9a8c818bc25b143992aa1e3886109c4496e173e0"
HARVESTER_v1_4_1_INITRD_SUM_amd64="b1ce39cd270dabbda3e49fe5b343e8eb32c4aadba76ea543e61f9388417866aec372d9e30133ae05a3ed2a4229b6d710cb8cf23f179072f873eb8ed7895ad0a1"
HARVESTER_v1_4_1_ROOTFS_SUM_amd64="f80e11f63798fb38430bbb90961c5d1f937b2bec1d83c068be4de4e3571a612bd16dcce92295d6cc431c0cf11d6d1a672dfbe8340d3414da9f11d45e96f1ae0e"
HARVESTER_v1_4_1_ISO_SUM_amd64="d736eb28b5859a722836549e800ec9d19ea535b6c531dcb70a2722f9a1c5c25434c2e3784141154e3a520c6501505444897c67b5be00edcf356f842d983e9209"
# 1.4.2
HARVESTER_v1_4_2_VMLINUZ_SUM_amd64="5d512a8359ddc45e057bcd4c2c60c3043f452779f316ac5d5fbd2050e4baf329337e1f20c899e2969596bbccc458ffd7e75914acfd820dc64ccc2e83c7b1307d"
HARVESTER_v1_4_2_INITRD_SUM_amd64="772ca208564388f8dd2de876dfccfb998196284cbabe8bda31ef8326b41dec7ad2aef605013de0d5a4edf848569f16eb5da13254bdfa75355b416ab0d40f2df4"
HARVESTER_v1_4_2_ROOTFS_SUM_amd64="21515863ecda6cc3e4ba890725101fb651261ea3268f2bfba7274efaf17bcb8a127e15d87a3bd5a0f0010db9b547f91103c231491790c61f32b0cce45e244546"
HARVESTER_v1_4_2_ISO_SUM_amd64="594557279012d3c5144a636ddb04cb864021e4bee8b0cc9bcda2a6192bd20e3799589f2bc643e4a27f28c6b3143e020fce2d565c657af37c3fa4aa4be59eb3c4"
# 1.4.3
HARVESTER_v1_4_3_VMLINUZ_SUM_amd64="91e662adfe93b6f9fa427e4b56972c72df8bdb211f9bb90199799454f566052b47cc31075ab64a2fc00f07faeb689856e91c3090430dfc862a363215921e1e16"
HARVESTER_v1_4_3_INITRD_SUM_amd64="8fd9ce996dae3be4f581dbf092e467c85881cf4fb315f1285aed755ab558e007e89a85cdebaaa576f89c022b863ba20c12d2604de5499c85196c9d11e15d0d29"
HARVESTER_v1_4_3_ROOTFS_SUM_amd64="4128ae7017d42caca992c6047c7f8b1caa0603cff00c3d0a4d88e1492f9bd2651f7ef205f892fc434a5ca7260e7611cd79430c1ec5db5156c99d3bf908988638"
HARVESTER_v1_4_3_ISO_SUM_amd64="4eff72da72d036c5c5c94660e64ae880639c9fe376141b5175c99c863593f6bd0b3a336e298e29990fcd84db505d9e655d4f2eacb634ed11efc081d0c1aa6057"
# 1.5.0
HARVESTER_v1_5_0_VMLINUZ_SUM_amd64="401dae4392e26cd28aea2b70f128064955ca3bea1b69021eb012650970e7265a7ed91be54e5a9fef9ea90c1c7ba41908ea60003fea6fcbcebf94be92930bc8ab"
HARVESTER_v1_5_0_INITRD_SUM_amd64="c705a4fe324f29ba6eea0d00210ec7249bd4a35dcd388c3e2c641a19b7bdc7483c2293df498c1b01dca830fda0ef9f46358a4b9d6a08aaee680c6ee3660c878d"
HARVESTER_v1_5_0_ROOTFS_SUM_amd64="8aec24c599d4ffe9f6dfeb0d623a9a08fbb9b6e2ee6670363cc64184b59793a2fd62e64fd89fc98ca31e93fc6a9881d2b2a344b4d562769ce89f633e67f06660"
HARVESTER_v1_5_0_ISO_SUM_amd64="df28e9bf8dc561c5c26dee535046117906581296d633eb2988e4f68390a281b6856a5a0bd2e4b5b988c695a53d0fc86e4e3965f19957682b74317109b1d2fe32"
# 1.5.1
HARVESTER_v1_5_1_VMLINUZ_SUM_amd64="91e662adfe93b6f9fa427e4b56972c72df8bdb211f9bb90199799454f566052b47cc31075ab64a2fc00f07faeb689856e91c3090430dfc862a363215921e1e16"
HARVESTER_v1_5_1_INITRD_SUM_amd64="de88a9f8cc455e015b83cd248c6c6ac6b3eee69909c4c8bda4465241af38999c5bb553f1cbb7a596ec038c83b5cb9af7dbe0f083f459c78203b635e3c28a9a57"
HARVESTER_v1_5_1_ROOTFS_SUM_amd64="b982d5e6b6f9b9bca5f448e8fec41f4e4468435705b4b38eeb749008b93c103af55bc8f0df4059b243aab48d8588af0fc1d5e1ff49bbee98d474f4558e7d5216"
HARVESTER_v1_5_1_ISO_SUM_amd64="1257e74c2d21f3777028a5c6c82c6ce3899aba175ef51d9695b11eedc6b2302f4dec76d815ee753a17e57a1ab37177fe1d5ab23cc64ae9087ffaaa35eba4a0b6"
# 1.5.2
HARVESTER_v1_5_2_VMLINUZ_SUM_amd64="beb42707c4a86d41b8943bea264f2c4f0892ad47c894a6afebccb6e60141fc55fa182b4441b2178b25479b579ca5fe2459933f580e718b7d0969738257939cfd"
HARVESTER_v1_5_2_INITRD_SUM_amd64="cf78843f451c8fe67f16c3601c54b86f4e1a3b7141addbbd9ac02ab406bd0ba83fd0f67f4701ebc4da25050cf110b56056697deb53e3623b1fed1ca88575fb55"
HARVESTER_v1_5_2_ROOTFS_SUM_amd64="2a31faf626cdc01d8a7b3626abefadc2e8d7fb02702e3314a25ca4ef12d46bcc30f9600152df735eb829ca45fd3825c4ced9756c17e2ce9463201281ea1c1e83"
HARVESTER_v1_5_2_ISO_SUM_amd64="fe189148de9921b2d9c3966c8bf10d7dbb7a3acbdb26e4b1669cbf1cff5cf96bdd7821217f8e92d10f82aa948fe3a1411070bc6ea9bbbf1dfb5c1689896bca8e"
# 1.6.0
HARVESTER_v1_6_0_VMLINUZ_SUM_amd64="beb42707c4a86d41b8943bea264f2c4f0892ad47c894a6afebccb6e60141fc55fa182b4441b2178b25479b579ca5fe2459933f580e718b7d0969738257939cfd"
HARVESTER_v1_6_0_INITRD_SUM_amd64="97b0b8683d0c2cc7a6bbc4ff81d606a6b0642b0bf2532f72db331c8a754be55968495b31f9121e89766fb71f509abfa8ae504324659a1e4206ca28b19ef33caa"
HARVESTER_v1_6_0_ROOTFS_SUM_amd64="44b01d66947bf971c93a29098b1a9f385edc6b1b386433ba96ffba7102f17542200d11faa0eca34f0c69b0faae7bd4cb3e4adc3ca5d59b42f3cace0690913a62"
HARVESTER_v1_6_0_ISO_SUM_amd64="9ffee4d575a35426036a84d02e7753601a399c5d152c3907ccd8e7e4bdb22954ff0f4f78e56321cb2d9277c7eb2784b4fcafa3fb7abc59cbb26b3086166943dc"
# 1.6.1
HARVESTER_v1_6_1_VMLINUZ_SUM_amd64="2f0a4c77e5ff60728f822d40db88756ccceaf09ddeb3a80f3ebd68706b02e75cf32363185239e1fa3d212157e72d03c7545f4e67ffd20982c54352ccf7d81fa0"
HARVESTER_v1_6_1_INITRD_SUM_amd64="f817bb37537f44076d54e4484f47aeb2e7d4b0c584c3bc293c82f8f2e20cc3b10cb2bdb78ad43bb9ef555603b0286d1a34404ecacbaa1bf5152e828fb7cfa1c8"
HARVESTER_v1_6_1_ROOTFS_SUM_amd64="7d2ba73dde4a45f24c9ab92856665ffb1da85d4c1c5c41e7811978346f36f5359ec9224e01f3f55c0777578c46c368a50eb1bed41d2a58430d319c09f96874c7"
HARVESTER_v1_6_1_ISO_SUM_amd64="a7192f5d5e21517d03d5e5cffe162026d8cd0691038f4c0eae5dc50d7ef416c935b233fc8bdc3bc02dcc7efaee6277e51bc4331867f4d9061d9ee3960324d63a"
# 1.7.0
HARVESTER_v1_7_0_VMLINUZ_SUM_amd64="a915c40d06db0345d6a3016e21224534efc531e415d2e8f29f22d02624a4acc0100a1182c10ffca18cf9d54a9b2b91d37bbf9713c09673f89c0370362a076e2b"
HARVESTER_v1_7_0_INITRD_SUM_amd64="d517f090300f2ac4a9ccc25025a3eda7d422fc607b87b2509709d741284b7271ff5d0e382eff9e0c9ec0a62f1704d2166de99a9d8c56592af3681607127ac645"
HARVESTER_v1_7_0_ROOTFS_SUM_amd64="91e791153b2b70643ee8f3e3f2140bfead3a94907d413547f07b6ec821076fef1b93e30939f42066fd57a9afd1f0de4a2aaef8080a84ca3e9936371282add51f"
HARVESTER_v1_7_0_ISO_SUM_amd64="e052134cf66781f3724e6b0da223a2b418a05ba0e98b7ccd93396f1aec058d61657220f0f82a2948fd7a48a2ac5924d8d9159d2732a930a14a3e704c16c82078"
# 1.7.1
HARVESTER_v1_7_1_VMLINUZ_SUM_amd64="a915c40d06db0345d6a3016e21224534efc531e415d2e8f29f22d02624a4acc0100a1182c10ffca18cf9d54a9b2b91d37bbf9713c09673f89c0370362a076e2b"
HARVESTER_v1_7_1_INITRD_SUM_amd64="1a5d355e33078a91b4bfb90da6668e0e66eeeae75952141fa9ccb9fcdbbeb65f65f7fe0f681eed7352cebff02944baa14ef24e76c24d7996f05daeaf1a61e3d1"
HARVESTER_v1_7_1_ROOTFS_SUM_amd64="d0a5df0bbefdf1a4ace0812140a0fb3fa549f511a4b3104a3ae6eb6cdbf3509963d6351088345aeb10ba2e4a3218abf8d40911a4eb068d69554f55e5fc36b94f"
HARVESTER_v1_7_1_ISO_SUM_amd64="381e6c6d09f4d5d1cb1b3813c1ad5dd8064618e5e5400b36fc26f05cea1425dd87659f93b7f34cd303d13289da7b34c5aa63ec935a8922c0e17ff733100ab361"
# 1.7.2
HARVESTER_v1_7_2_VMLINUZ_SUM_amd64="6d6a485f35bf8512bb0a34f1683f4d000dd2cee8c958c8b9002482ac2a7e0a3c314ff969b04169a0fb9d1cbc40a03e81d21afb984ac2f02ce1a1dd1e72084ae0"
HARVESTER_v1_7_2_INITRD_SUM_amd64="941e80ccbd3c86c6bc75d7507427702e0f66a734e1d048f046dbcfe6c57a93738cc3e4493c82917af7a51e297ada89cb0f085064000a2136614c34148e444589"
HARVESTER_v1_7_2_ROOTFS_SUM_amd64="85ab9ae9a05a243f944e9d771aa1036ea3f8cd7fef45e260072cb443944e1250817e18cb9313eed2bbef3e5b1415a7e469698840b5213bf9d86b9eee43830834"
HARVESTER_v1_7_2_ISO_SUM_amd64="6574e28be27adf3966ff45cc95a3a67221e1254aad72ecf1641291c0665ce281616943002a82b915b5e79108f4ccb03586b38b4b1787a6ed22a8ff984e7dae03"
# 1.7.3
HARVESTER_v1_7_3_VMLINUZ_SUM_amd64="5f6cfaee3be86b682140dec0511ab0ca95ac0345aac92abb5f0f66197c878a8c31130f6706fa20d6bf304575e3a8fb8149507110792c49514877ac0c97de1089"
HARVESTER_v1_7_3_INITRD_SUM_amd64="af1dc5ce98f172361ff92ad7b04caf5b6a7880314563b23fa5c6c0e719a142b36ae42eca92e3b12cc9a7c50b4d4a8187c52374fd77fcfa115a0bc6403201eb27"
HARVESTER_v1_7_3_ROOTFS_SUM_amd64="96758d96dcfe9048436a2bc84ad8cd1306e8a7f42f3f0e8fd23ba185e4c4ce635abd8dc3c91ef076aed88b862a0144abf11e7c75c4df8f1b83870e42901126c8"
HARVESTER_v1_7_3_ISO_SUM_amd64="f215fa9e7f4f05ac79e19ac4dd25e0a9191cc1e45838a1512b830010bc10fccb00f97c1ecd317041444e3beb82b2f86077b90bdd87119ad7ff2b3693a57f08ac"
# 1.8.0
HARVESTER_v1_8_0_VMLINUZ_SUM_amd64="a86d11f2276d6f57ae400a8596b18e58010514c3059a44257d10d3a22096446a44e8d0ec831e90f3a8a1cfd091b552f058674b4d9dfa01c2b7425b872d4ce3ac"
HARVESTER_v1_8_0_INITRD_SUM_amd64="07f40f173baeb4e2776d3d74afddc7cc5519b2847fb57746e82a1e994f87a36a8cbfaf0c2434356bdca0ee427eba4b7185d4d714d336e467f3fcdc1130aeaa85"
HARVESTER_v1_8_0_ROOTFS_SUM_amd64="8b74f814071c1cf250fccff68f1d344c0df0cd32e2b474ca858b9045ef5a0bdaa345db460286a188a8a814f88cd614145b5abdf8dbe0a98ac45f68ac0f071cdc"
HARVESTER_v1_8_0_ISO_SUM_amd64="dcbe2b2ba47e1f15854eb054f0cf5a5efe711db7aa86c4a4e50410e0f12aa5481085f99b85e62e89ddb53b95b61dc859b8568152f986be7d4168fd6b8ead026a"
# 1.8.1
HARVESTER_v1_8_1_VMLINUZ_SUM_amd64="6aea2747ec2fecf8eaac22e20ef30ec2440d02bc5bd210cf897d311004e25472a1361bbafd9bf3032de249793f63b9a81074c686ec9d381262fb2afab883ab80"
HARVESTER_v1_8_1_INITRD_SUM_amd64="892a0a7d3d7b07c872e4efe9958a97329cbb8ebf4e7eb762f5aaa6919b0543778700f5ba358a7b3e597a8c7e1620e0ebba069cb9efde3b46e9f2a7c6977c8119"
HARVESTER_v1_8_1_ROOTFS_SUM_amd64="8418fb5a3b72a37c9862a78dcf17e787ab89a74fcd040bd17c144f72ec4f1dda9fd16945e50710991e74b355a737d097f8706eebec7260161187385933bd5e5c"
HARVESTER_v1_8_1_ISO_SUM_amd64="b1950e7d0543b813711e1b5006eafe1bb042cc3625449180a987a21d31bc70de9111df270b7911fafbfbd53a86b834f7f8f3fbfcd2ad81ee86fa2d9f1bd8a5a0"
# 1.8.2
HARVESTER_v1_8_2_VMLINUZ_SUM_amd64="887f4cf4ddd096ecdbc47163af5301b2a15ba7e27fd26f1dfcca135736fea7555c0d0d4f07a2d0af550f650dc2a28212cfb86b1ee17d26f89c54790134daedeb"
HARVESTER_v1_8_2_INITRD_SUM_amd64="b87df1711a138c3f0e71941eff9ed97ea7e1fb30c79ff0aa4d4e00540ef425ac394768af6f7ff49e35cd5b17501fa46fb74f7c8e6ec02d1d29dba04fcd8251b0"
HARVESTER_v1_8_2_ROOTFS_SUM_amd64="b26d476dbc6528c709d31b99220b7ed21e9a39d29fe8ab4062869f9cb88cf96306525a616859ab6dd956fbc27a3673eeecc6aeb1ab6249c5b0f276e888f66c34"
HARVESTER_v1_8_2_ISO_SUM_amd64="3f53f3a38b6496b86e8f23912999bb32ac7d93caba5b1245598390145dae369fd1dd54fff0fbc8839b13ebae8be295695bbf33356920a979b684ea75e5d18625"
# 1.9.0
HARVESTER_v1_9_0_VMLINUZ_SUM_amd64="eb2c7ca4f55f7424832ea967de162d442d5a18e13af3d3948347018169b8466121bb7be5005289a33ad332e78b8031417d8303b961344568658285d2ae46aac4"
HARVESTER_v1_9_0_INITRD_SUM_amd64="6cc1c69f5f765cf1bb48aa6286fd29c4b474d73502c48c127103950af0633ebac3243d110e6028882e029d726e9c45bfe3050606e25ed177419fd834a7e4b690"
HARVESTER_v1_9_0_ROOTFS_SUM_amd64="5205c988ff6d067cc4bf4fe4cd3849b0e4a5392a5f11c56b5a19bb5f3949799d21187f40ff49b250559cf34056ca1e07c6672d0acbf6e05350cd588cf0001e04"
HARVESTER_v1_9_0_ISO_SUM_amd64="bf2e4a8d0b395a601d0ee7fbfeedbe74f7f9ce8b976ea84f38eb83b61a7dcfbf99ab9312887093f3529e65436e1fa20d55c5fb0e01bd8b2941f4dc8038d193ba"
# 1.9.1
HARVESTER_v1_9_1_VMLINUZ_SUM_amd64="0b08424b3f429e35fa58051ba0e1ea46015df7f6b7a611ea03fd5c1004bd026c9b046daa13980180aa14b6d02345a5de355d12cf8c3e566630e84a6fc31b0dea"
HARVESTER_v1_9_1_INITRD_SUM_amd64="7f69ce853c01eddf08e6f3576149ed2daab7411ceacc7416ec2ea6db2b25a526a41cbc9b4e30b5245e2b2f8c18e5ee84f72c3e0c025a5b7bdde68bb22df4af22"
HARVESTER_v1_9_1_ROOTFS_SUM_amd64="6b10b21f3438225738851bca556e99c33b570ff72fe6afda84758d8fba2ddce44a4593d2de5c3d8d8ca531c2a123e4f0df2d1a52ec31806f6cd93805cfef5436"
HARVESTER_v1_9_1_ISO_SUM_amd64="789d52e412074225708bc42c598889b13644d4b32686bebd11befdf6e1c73fc0e324413dbf420c6792f22488f17b13c57cd8ec935da8ddcf0c28e2e92939e932"

# Download the files needed to start the nested VM
sudo curl -L -o /etc/nginx/nginx.conf \
    https://raw.githubusercontent.com/rancher/harvester-cloud/refs/heads/main/modules/harvester/deployment-script/nginx_conf.tpl
echo "$${NGINX_CONF_SUM}  /etc/nginx/nginx.conf" | sha512sum -c -
sudo curl -L -o /srv/www/harvester/vlan1.xml \
    https://raw.githubusercontent.com/rancher/harvester-cloud/refs/heads/main/modules/harvester/deployment-script/qemu_vlan1_xml.tpl
echo "$${VLAN1_XML_SUM}  /srv/www/harvester/vlan1.xml" | sha512sum -c -
sudo curl -L -o /etc/systemd/system/socat-proxy.service \
    https://raw.githubusercontent.com/rancher/harvester-cloud/refs/heads/main/modules/harvester/deployment-script/socat_proxy_service.tpl
echo "$${SOCAT_SERVICE_SUM}  /etc/systemd/system/socat-proxy.service" | sha512sum -c -
sudo curl -L -o /usr/local/bin/restart_harvester_vms_script.sh \
    https://raw.githubusercontent.com/rancher/harvester-cloud/refs/heads/main/modules/harvester/deployment-script/restart_harvester_vms_script_sh.tpl
echo "$${RESTART_HARV_VM_SCRIPT_SUM}  /usr/local/bin/restart_harvester_vms_script.sh" | sha512sum -c -
HARV_VERSION="${version}"
SAFE_VERSION="$${HARV_VERSION//./_}"
VAR_VMLINUZ="HARVESTER_$${SAFE_VERSION}_VMLINUZ_SUM_amd64"
VAR_INITRD="HARVESTER_$${SAFE_VERSION}_INITRD_SUM_amd64"
VAR_ROOTFS="HARVESTER_$${SAFE_VERSION}_ROOTFS_SUM_amd64"
VAR_ISO="HARVESTER_$${SAFE_VERSION}_ISO_SUM_amd64"
sudo curl -L -o /srv/www/harvester/harvester-${version}-vmlinuz-amd64 \
    https://github.com/harvester/harvester/releases/download/${version}/harvester-${version}-vmlinuz-amd64
echo "$${!VAR_VMLINUZ}  /srv/www/harvester/harvester-${version}-vmlinuz-amd64" | sha512sum -c -
sudo curl -L -o /srv/www/harvester/harvester-${version}-initrd-amd64 \
    https://github.com/harvester/harvester/releases/download/${version}/harvester-${version}-initrd-amd64
echo "$${!VAR_INITRD}  /srv/www/harvester/harvester-${version}-initrd-amd64" | sha512sum -c -
sudo curl -L -o /srv/www/harvester/harvester-${version}-rootfs-amd64.squashfs \
    https://releases.rancher.com/harvester/${version}/harvester-${version}-rootfs-amd64.squashfs
echo "$${!VAR_ROOTFS}  /srv/www/harvester/harvester-${version}-rootfs-amd64.squashfs" | sha512sum -c -
sudo curl -L -o /srv/www/harvester/harvester-${version}-amd64.iso \
    https://releases.rancher.com/harvester/${version}/harvester-${version}-amd64.iso
echo "$${!VAR_ISO}  /srv/www/harvester/harvester-${version}-amd64.iso" | sha512sum -c -

# Initialize new disks and reuse configured mounts on subsequent boots.
for i in $(seq 1 "${count}"); do
  mount_dir="/mnt/datadisk$i"
  if part=$(findmnt --fstab --evaluate --noheadings --output SOURCE --mountpoint "$mount_dir"); then
    if [ ! -b "$part" ]; then
      echo "Error: cannot resolve a single block device for $mount_dir in /etc/fstab." >&2
      exit 1
    fi
  else
    if findmnt --mountpoint "$mount_dir" >/dev/null; then
      echo "Error: $mount_dir is mounted without a matching /etc/fstab entry." >&2
      exit 1
    fi
    if [[ "${disk_name}" == /dev/sd ]]; then
      disk="${disk_name}$(printf "\x$(printf %x $((${disk_structure} + i)))")"
      part="$${disk}1"
    elif [[ "${disk_name}" == /dev/nvme ]]; then
      disk="${disk_name}$${i}n1"
      part="$${disk}p1"
    elif [[ "${disk_name}" == /dev/nvme0 ]]; then
      disk="${disk_name}n$((i + 1))"
      part="$${disk}p1"
    else
      echo "Error: unsupported disk type ${disk_name}." >&2
      exit 1
    fi
    if [ ! -b "$disk" ]; then
      echo "Error: disk $disk does not exist." >&2
      exit 1
    fi
    if ! signatures=$(sudo wipefs --no-act --noheadings --output TYPE -- "$disk"); then
      echo "Error: could not check signatures on $disk." >&2
      exit 1
    fi
    if [ -n "$signatures" ]; then
      echo "Error: refusing to format $disk because it already has a filesystem or partition table." >&2
      exit 1
    fi

    echo "Partitioning disk $disk for $mount_dir..."
    sudo parted --script "$disk" mklabel gpt
    sudo parted --script "$disk" mkpart primary ext4 0% 100%
    sudo mkfs.ext4 "$part"
    uuid=$(sudo blkid --probe --match-tag UUID --output value -- "$part")
    printf 'UUID=%s %s ext4 defaults 0 0\n' "$uuid" "$mount_dir" | sudo tee -a /etc/fstab
  fi

  if ! mounted_part=$(findmnt --noheadings --output SOURCE --mountpoint "$mount_dir"); then
    sudo mkdir -p -- "$mount_dir"
    sudo mount -- "$mount_dir"
    mounted_part=$(findmnt --noheadings --output SOURCE --mountpoint "$mount_dir")
  fi
  if [ ! "$mounted_part" -ef "$part" ]; then
    echo "Error: $mount_dir is mounted from $mounted_part, expected $part." >&2
    exit 1
  fi
done
echo "Configuration completed successfully for ${count} disks."

# Readiness marker for Terraform: written only after the downloads are verified and all data disks are mounted
touch /tmp/harvester_download_done
