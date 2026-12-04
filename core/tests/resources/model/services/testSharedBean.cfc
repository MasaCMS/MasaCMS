/**
* A bean that lives outside a "beans" or "entities" folder, so it is registered
* as a singleton. Used to check that the JSON API never applies request data to
* a shared instance, even when it extends mura.bean.bean.
*/
component entityName="testSharedBean" extends="mura.bean.bean" {
}
