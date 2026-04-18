variable "cluster_name"         { type = string }
variable "cluster_version"      { type = string  default = "1.29" }
variable "env"                  { type = string }
variable "vpc_id"               { type = string }
variable "private_subnet_ids"   { type = list(string) }
variable "intra_subnet_ids"     { type = list(string) }
variable "system_node_min"      { type = number  default = 2 }
variable "system_node_max"      { type = number  default = 6 }
variable "system_node_desired"  { type = number  default = 2 }
variable "common_tags"          { type = map(string) default = {} }
