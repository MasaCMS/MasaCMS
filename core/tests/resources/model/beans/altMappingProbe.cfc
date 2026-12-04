/**
* A transient bean that extends the base bean through the muraWRM mapping
* instead of mura.*, as an add-on may do. It must still be treated as an
* entity bean.
*/
component entityName="testAltMappingProbe" extends="muraWRM.core.mura.bean.bean" {
}
