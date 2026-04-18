variable "cluster_name"    { type = string }
variable "env"             { type = string }
variable "vpc_cidr"        { type = string  default = "10.0.0.0/16" }
variable "public_subnets"  { type = list(string) }
variable "private_subnets" { type = list(string) }
variable "intra_subnets"   { type = list(string) }
variable "common_tags"     { type = map(string) default = {} }
