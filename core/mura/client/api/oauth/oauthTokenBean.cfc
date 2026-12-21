component extends="mura.bean.beanORM" entityName='oauthToken' table="toauthtokens" hint="This provides OAuth Token functionality" {
    property name="token" fieldtype="id" length=150;
    property name="granttype" datatype="varchar" default="client_credentials";
    property name="client" fieldtype="many-to-one" cfc="oauthClient" fkcolumn="clientid" required=true;
    property name="user" fieldtype="many-to-one" cfc="user" fkcolumn="userid";
    property name="expires" datatype="datetime" required=true;
    property name="data" datatype="text";
    property name="accessCode" datatype="varchar" fieldtype="index";

    function save(){
        if(isValid('uuid',get('token'))){
            // The token is an opaque random id. Its key column is 150 characters, enough for the
            // "000" prefix plus the largest hash the default algorithm can return (SHA-512, 128).
            set('token',"000" & hash(encrypt(get('token'),generateSecretKey('AES')),getBean('configBean').getDefaultHashAlgorithm()));
        }

        if(!isDate(get('expires'))){
            if(listFind('client_credentials,authorization_code',get('granttype'))){
                set('expires',dateAdd('n',60,now()));
            } else {
                set('expires',dateAdd('yyyy',100,now()));
            }
        }

        super.save(argumentCollection=arguments);
        return this;
    }

    function getExpiresIn(){
        return dateDiff('s',now(),get('expires'));
    }

    function getExpiresAt(){
        return getBean('utility').getEpochTime(get('expires'));
    }

    function isExpired(){
        return (getExpiresIn() <= 0);
    }

		function getTokenInfo(){
			var data=get('data');
			if(isJSON(data)){
				data=deserializeJSON(data);
				if(isStruct(data) && isDefined('data.mura')){
					var data=data.mura;
					structDelete(data,'csrfsecretkey');
					structDelete(data,'csrfusedtokens');
					structDelete(data,'isloggedin');
					structDelete(data,'lastlogin');
					structDelete(data,'password');
					return data;
				} else {
					return {};
				}
			} else {
				return {};
			}
		}

}
