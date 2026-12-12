# Resumen de Evidencias en Vivo — EFT AUY1103

- **Fecha ejecución:** 2026-12-12T19:44:49-03:00
- **Cuenta AWS:** `897457304579` | **Región:** `us-east-1`
- **Repositorio GitHub:** https://github.com/frflefil/eft-cloudcode

## URLs en Vivo (Abrir en Navegador)
- **Sitio Web Estático (Nginx):** http://duoc-caro-flefil-dev-web-2139265999.us-east-1.elb.amazonaws.com
- **JSON de Estado Web:** http://duoc-caro-flefil-dev-web-2139265999.us-east-1.elb.amazonaws.com/status.json
- **Backends Docker (Round-Robin 3 nodos):** http://duoc-caro-flefil-dev-api-1802301797.us-east-1.elb.amazonaws.com
- **JSON de Salud Backends:** http://duoc-caro-flefil-dev-api-1802301797.us-east-1.elb.amazonaws.com/health.json
- **Endpoint RDS MySQL 8.0:** `duoc-caro-flefil-dev-mysql.clhtxcrwfa8i.us-east-1.rds.amazonaws.com:3306`

## Enlaces Directos a Consola AWS
- **S3 Backend Remoto (`terraform.tfstate`):** https://us-east-1.console.aws.amazon.com/s3/buckets/duoc-caro-flefil-tfstate-897457304579?region=us-east-1&prefix=eft/dev/
- **S3 Assets (`manifests/` y `assets/`):** https://us-east-1.console.aws.amazon.com/s3/buckets/duoc-caro-flefil-assets-897457304579?region=us-east-1
- **VPC y Subredes:** https://us-east-1.console.aws.amazon.com/vpcconsole/home?region=us-east-1#vpcs:
- **Instancias EC2 (4 activas tras Ítem II):** https://us-east-1.console.aws.amazon.com/ec2/home?region=us-east-1#Instances:
- **Load Balancers:** https://us-east-1.console.aws.amazon.com/ec2/home?region=us-east-1#LoadBalancers:
- **Target Groups (Health Checks):** https://us-east-1.console.aws.amazon.com/ec2/home?region=us-east-1#TargetGroups:
- **Security Group Web (Drift reconciliado):** https://us-east-1.console.aws.amazon.com/ec2/home?region=us-east-1#SecurityGroup:groupId=sg-0d8b5daf723d7af60
- **Security Group API (Regla 8080 Ítem II):** https://us-east-1.console.aws.amazon.com/ec2/home?region=us-east-1#SecurityGroup:groupId=sg-09648d9022d535873
- **RDS MySQL 8.0:** https://us-east-1.console.aws.amazon.com/rds/home?region=us-east-1#databases:

## Enlaces Directos al Código en GitHub
- **Backend Remoto:** https://github.com/frflefil/eft-cloudcode/blob/main/backend.tf
- **Data Sources (6):** https://github.com/frflefil/eft-cloudcode/blob/main/data.tf
- **Funciones Internas y Matriz 4 Ambientes:** https://github.com/frflefil/eft-cloudcode/blob/main/locals.tf
- **Módulos del Registry + Red:** https://github.com/frflefil/eft-cloudcode/blob/main/network.tf
- **Módulos Locales (`security_group` y `servidor`):** https://github.com/frflefil/eft-cloudcode/tree/main/modules
- **Ambientes (`dev`, `qa`, `staging`, `prod`):** https://github.com/frflefil/eft-cloudcode/tree/main/environments
- **Bitácora de Depuración:** https://github.com/frflefil/eft-cloudcode/blob/main/BITACORA_DEPURACION.md
